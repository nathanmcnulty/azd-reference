BeforeAll {
  Import-Module (Join-Path $PSScriptRoot '../tooling/Maester-SharedRestorationPlan.psm1') -Force
  $module = Get-Module Maester-SharedRestorationPlan
  function Copy-TestValue($v) { $v | ConvertTo-Json -Depth 16 | ConvertFrom-Json -AsHashtable -Depth 16 -DateKind String }
  function Update-TestEvidence {
    $evidence.journalHash = & $module { param($j) Get-SharedHash $j } $journal
    $evidence.observations[0].expected = Copy-TestValue $journal.records[0].expected
    $evidence.observations[0].exactIds = Copy-TestValue $journal.records[0].exactIds
  }
  function Get-TestPlan { Get-MaesterSharedRestorationPlan -Journal $journal -Binding $binding -Evidence $evidence -Protection $protection -Now $now }
  function Set-TestGrantInventory {
    $evidence.observations[0].grantInventory = @{
      complete = $true
      observedUtc = $now.AddSeconds(-45).ToString('o')
      entries = @(@{
        grantId = $record.exactIds.grantId
        clientId = $record.expected.clientId
        resourceId = $record.expected.resourceId
        consentType = 'AllPrincipals'
        principalId = $null
        scopes = @($evidence.observations[0].values.scopes.Clone())
      })
    }
  }
  function Set-TestGrant {
    $record.kind = 'OAuth2PermissionGrant'
    $record.key = 'grant:test'
    $record.expected = @{clientId='55555555-5555-4555-8555-555555555555';resourceId='66666666-6666-4666-8666-666666666666';consentType='AllPrincipals'}
    $record.exactIds = @{grantId='opaque-grant-id'}
    $record.before = @{scopes=@('User.Read')}
    $record.after = @{scopes=@('User.Read','Group.Read.All')}
    $evidence.observations[0].principalId = $null
    $evidence.observations[0].values = Copy-TestValue $record.after
    Update-TestEvidence
    Set-TestGrantInventory
  }
  function Set-TestEasyAuth {
    $record.kind = 'WebAppAuthConfiguration'
    $record.key = 'auth:test'
    $site = "$($binding.resourceGroupId)/providers/Microsoft.Web/sites/maester/slots/staging"
    $record.expected = @{webAppResourceId=$site;appId=$record.expected.appId}
    $record.exactIds = @{webAppResourceId=$site}
    $record.before = @{
      enabled=$true;issuer="https://login.microsoftonline.com/$($binding.tenantId)/v2.0";allowedAudiences=@()
      allowedGroups=@();excludedPaths=@('/ready');requireAuthentication=$false;requireHttps=$true
      unauthenticatedClientAction='Return401';defaultProvider='azureactivedirectory';tokenStoreEnabled=$false
      clientId=$record.expected.appId
    }
    $record.after = Copy-TestValue $record.before
    $record.after.requireAuthentication = $true
    $evidence.observations[0].authSettingsResourceId = "$site/config/authsettingsV2"
    $evidence.observations[0].values = Copy-TestValue $record.after
    $protection.groupIds = @()
    Update-TestEvidence
  }
}
Describe 'Offline shared mutation concurrency contract' {
  BeforeEach {
    $now = [DateTimeOffset]::Parse('2026-10-21T18:00:00+00:00')
    $binding = @{ environmentName='shared-test'; solutionName='maester'; tenantId='11111111-1111-4111-8111-111111111111'; subscriptionId='22222222-2222-4222-8222-222222222222'; setupClientId='33333333-3333-4333-8333-333333333333'; resourceGroupId='/subscriptions/22222222-2222-4222-8222-222222222222/resourceGroups/shared-test' }
    $before = @{redirectUris=@('https://example.test/original'); identifierUris=@(); groupMembershipClaims='None'; enableIdTokenIssuance=$false; enableAccessTokenIssuance=$false}
    $after = @{redirectUris=@('https://example.test/new'); identifierUris=@(); groupMembershipClaims='SecurityGroup'; enableIdTokenIssuance=$true; enableAccessTokenIssuance=$false}
    $record = @{ operationId='44444444-4444-4444-8444-444444444444'; key='application-config:test'; kind='ApplicationConfiguration'; planHash=('a'*64); ownership='Mutation'; state='applied'; expected=@{applicationObjectId='55555555-5555-4555-8555-555555555555';appId='66666666-6666-4666-8666-666666666666'}; exactIds=@{applicationObjectId='55555555-5555-4555-8555-555555555555'}; before=$before; after=$after; coveredByOperationId=$null; createdUtc=$now.AddMinutes(-3).ToString('o'); updatedUtc=$now.AddMinutes(-2).ToString('o') }
    $journal = @{schemaVersion='1.0';binding=$binding;records=@($record)}
    $evidence = @{schemaVersion='1.0';binding=(Copy-TestValue $binding);journalHash='';observations=@(@{operationId=$record.operationId;observedUtc=$now.AddMinutes(-1).ToString('o');state='present';expected=(Copy-TestValue $record.expected);exactIds=(Copy-TestValue $record.exactIds);values=(Copy-TestValue $after)})}
    $protection = @{applicationObjectIds=@();appIds=@();servicePrincipalIds=@()}
    Update-TestEvidence
  }
  It 'identifies a captured matching afterstate as review-only and never executable' {
    $p = Get-TestPlan
    $p.operations[0].status | Should -BeExactly 'reviewCandidate'
    $p.operations[0].reason | Should -BeExactly 'capturedAfterStateMatches'
    $p.executable | Should -BeFalse
    $p.authoritativeProviderRead | Should -BeFalse
    foreach ($field in @('mutationAllowed','deletionAllowed','adoptionAllowed')) { $p.operations[0][$field] | Should -BeFalse }
    $p.planHash | Should -Match '^[0-9a-f]{64}$'
  }
  It 'is deterministic, does not mutate inputs, and discloses no before/current payload' {
    $original = @($journal,$evidence,$protection) | ConvertTo-Json -Depth 16 -Compress
    $first = Get-TestPlan | ConvertTo-Json -Depth 16 -Compress
    $second = Get-TestPlan | ConvertTo-Json -Depth 16 -Compress
    $first | Should -BeExactly $second
    (@($journal,$evidence,$protection) | ConvertTo-Json -Depth 16 -Compress) | Should -BeExactly $original
    $first | Should -Not -Match 'example.test|redirectUris|55555555'
  }
  It 'recognizes already-before without claiming this deployment restored it' {
    $evidence.observations[0].values=Copy-TestValue $before
    $p=Get-TestPlan; $p.operations[0].status | Should -BeExactly 'alreadyAtBefore'
    $p.operations[0].reason | Should -BeExactly 'noWriteNeededNotRestoreProof'
  }
  It 'keeps an originally no-op change non-executable' {
    $record.after=Copy-TestValue $before; $evidence.observations[0].values=Copy-TestValue $before; Update-TestEvidence
    (Get-TestPlan).operations[0].status | Should -BeExactly 'alreadyAtBefore'
  }
  It 'preserves concurrent unrelated edits instead of merging fields or subtracting arrays' {
    $evidence.observations[0].values.redirectUris += 'https://other.example.test/callback'
    (Get-TestPlan).operations[0].reason | Should -BeExactly 'concurrentChangeConflict'
  }
  It 'distinguishes explicit null and empty arrays' {
    $record.before.identifierUris=$null; $record.after.identifierUris=@('api://example'); $evidence.observations[0].values.identifierUris=@(); Update-TestEvidence
    (Get-TestPlan).operations[0].reason | Should -BeExactly 'concurrentChangeConflict'
  }
  It 'does not conflate false and missing values' {
    $evidence.observations[0].values.Remove('enableAccessTokenIssuance')
    { Get-TestPlan } | Should -Throw '*missing*'
  }
  It 'requires complete before and after projections' {
    $record.before.Remove('redirectUris'); Update-TestEvidence
    { Get-TestPlan } | Should -Throw '*missing*'
  }
  It 'rejects coercible scalar arrays and string flags' {
    $evidence.observations[0].values.redirectUris=''; {Get-TestPlan} | Should -Throw '*arrays*'
    $evidence.observations[0].values.redirectUris=@(); $evidence.observations[0].values.enableIdTokenIssuance=''
    {Get-TestPlan} | Should -Throw '*Boolean*'
  }
  It 'rejects duplicate array members and unknown sensitive metadata' {
    $evidence.observations[0].values.redirectUris=@('https://example.test/a','https://example.test/a'); {Get-TestPlan} | Should -Throw '*unique*'
    $evidence.observations[0].values=Copy-TestValue $after; $evidence.observations[0].values.clientSecret='synthetic-not-secret'; {Get-TestPlan} | Should -Throw '*unsupported*'
  }
  It 'rejects journal and tenant binding mismatches' {
    $evidence.journalHash='b'*64; {Get-TestPlan} | Should -Throw '*exact journal*'
    Update-TestEvidence; $evidence.binding.environmentName='other'; {Get-TestPlan} | Should -Throw '*binding*'
  }
  It 'rejects non-scalar evidence schema versions and journal hashes' -ForEach @(
    @{ field = 'schemaVersion'; value = @(); message = '*schema or binding*' }
    @{ field = 'schemaVersion'; value = @('1.0'); message = '*schema or binding*' }
    @{ field = 'journalHash'; value = @(); message = '*exact journal*' }
  ) {
    if ($field -eq 'journalHash') { $record.updatedUtc = $now.AddMinutes(-3).ToString('o') }
    $evidence[$field] = $value
    { Get-TestPlan } | Should -Throw $message
  }

  It 'rejects non-scalar journal versions even when the evidence hashes the supplied journal' {
    $journal.schemaVersion = @()
    Update-TestEvidence
    { Get-TestPlan } | Should -Throw '*journal schema*'
  }

  It 'rejects ordinal differences in the selected environment, journal hash and exact provider identity' -ForEach @(
    @{ field = 'environment'; message = '*schema or binding*' }
    @{ field = 'journal'; message = '*exact journal*' }
    @{ field = 'provider'; message = '*exact receipt*' }
  ) {
    $softHyphen = [char]0x00ad
    switch ($field) {
      'environment' { $evidence.binding.environmentName = $evidence.binding.environmentName.Insert(1, $softHyphen) }
      'journal' { $evidence.journalHash = $evidence.journalHash.Insert(1, $softHyphen) }
      'provider' { $evidence.observations[0].exactIds.applicationObjectId = $record.expected.applicationObjectId.Insert(1, $softHyphen) }
    }
    { Get-TestPlan } | Should -Throw $message
  }

  It 'treats a soft-hyphen difference in an otherwise identical provider value as a concurrent change' {
    $evidence.observations[0].values.redirectUris[0] += [char]0x00ad
    (Get-TestPlan).operations[0].reason | Should -BeExactly 'concurrentChangeConflict'
  }

  It 'rejects a culture-equivalent journal state before restoration classification' {
    $record.state = $record.state.Insert(2, [char]0x00ad)
    Update-TestEvidence
    { Get-TestPlan } | Should -Throw '*invalid ownership or state value*'
  }

  It 'rejects conflicting exact provider IDs and tuple values' {
    $evidence.observations[0].exactIds.applicationObjectId='77777777-7777-4777-8777-777777777777'; {Get-TestPlan} | Should -Throw '*identity*'
    Update-TestEvidence; $evidence.observations[0].expected.appId='77777777-7777-4777-8777-777777777777'; {Get-TestPlan} | Should -Throw '*identity*'
  }
  It 'rejects duplicate and foreign operation observations' {
    $evidence.observations += Copy-TestValue $evidence.observations[0]; {Get-TestPlan} | Should -Throw '*Duplicate*'
    $evidence.observations=@($evidence.observations[0]); $evidence.observations[0].operationId='77777777-7777-4777-8777-777777777777'; {Get-TestPlan} | Should -Throw '*one supported*'
  }
  It 'blocks missing stale absent and unknown observations without inferring restoration' {
    $saved=Copy-TestValue $evidence.observations[0]; $evidence.observations=@(); (Get-TestPlan).operations[0].reason | Should -BeExactly 'observationMissing'
    $evidence.observations=@($saved); $evidence.observations[0].observedUtc=$now.AddMinutes(-20).ToString('o'); $record.createdUtc=$now.AddMinutes(-30).ToString('o'); $record.updatedUtc=$now.AddMinutes(-25).ToString('o'); Update-TestEvidence
    (Get-TestPlan).operations[0].reason | Should -BeExactly 'observationStale'
    $evidence.observations[0].observedUtc=$now.AddMinutes(-1).ToString('o'); $evidence.observations[0].state='absent';$evidence.observations[0].values=@{}
    (Get-TestPlan).operations[0].reason | Should -BeExactly 'targetAbsentNotRestored'
    $evidence.observations[0].state='unknown'; (Get-TestPlan).operations[0].reason | Should -BeExactly 'currentStateUnknown'
  }
  It 'rejects future timestamps and observations with values while absent' {
    $evidence.observations[0].observedUtc=$now.AddSeconds(1).ToString('o'); {Get-TestPlan} | Should -Throw '*Future*'
    $evidence.observations[0].observedUtc=$now.AddMinutes(-1).ToString('o'); $evidence.observations[0].state='absent'; {Get-TestPlan} | Should -Throw '*Unavailable*'
  }
  It 'blocks observations captured before the applied checkpoint or malformed receipt chronology' {
    $evidence.observations[0].observedUtc=$now.AddMinutes(-4).ToString('o'); (Get-TestPlan).operations[0].reason | Should -BeExactly 'observationPredatesReceipt'
    $record.createdUtc=$now.ToString('o'); Update-TestEvidence; (Get-TestPlan).operations[0].reason | Should -BeExactly 'observationPredatesReceipt'
  }
  It 'blocks protected application IDs without changing their receipts' {
    $protection.appIds=@($record.expected.appId); (Get-TestPlan).operations[0].reason | Should -BeExactly 'protectedIdentity'
    $protection.appIds=@(); $protection.applicationObjectIds=@($record.expected.applicationObjectId); (Get-TestPlan).operations[0].reason | Should -BeExactly 'protectedIdentity'
  }
  It 'cannot use the setup client as an adopted application' {
    $record.expected.appId=$binding.setupClientId; Update-TestEvidence; {Get-TestPlan} | Should -Throw '*protected setup client*'
  }
  It 'blocks unresolved partial writes, deleting, deleted and conflict receipts' {
    foreach($state in @('pending','deleting','deleted','conflict')) {
      $record.state=$state; if($state -eq 'pending') {$record.exactIds=@{}} else {$record.exactIds=@{applicationObjectId=$record.expected.applicationObjectId}}
      Update-TestEvidence; (Get-TestPlan).operations[0].reason | Should -BeExactly 'receiptNotApplied'
    }
  }
  It 'refuses implicit repeated generations even with different keys and a terminal predecessor' {
    $prior=Copy-TestValue $record; $prior.operationId='77777777-7777-4777-8777-777777777777'; $prior.key='application-config:prior';$prior.state='deleted'
    $journal.records=@($prior,$record);Update-TestEvidence
    (Get-TestPlan).operations[1].reason | Should -BeExactly 'repeatedTargetNeedsGenerationContract'
    $journal.records=@($record,$prior); Update-TestEvidence
    (Get-TestPlan).operations[0].reason | Should -BeExactly 'repeatedTargetNeedsGenerationContract'
  }
  It 'blocks conflicting immutable application pairs but keeps independent targets separate' {
    foreach ($changedField in @('appId','applicationObjectId')) {
      $prior=Copy-TestValue $record; $prior.operationId='77777777-7777-4777-8777-777777777777'; $prior.key='application-config:prior'; $prior.state='deleted'
      $prior.expected[$changedField]='88888888-8888-4888-8888-888888888888'
      $prior.exactIds.applicationObjectId=$prior.expected.applicationObjectId
      $journal.records=@($record,$prior); Update-TestEvidence
      (Get-TestPlan).operations[0].reason | Should -BeExactly 'repeatedTargetNeedsGenerationContract'
    }
    $prior.expected.appId='99999999-9999-4999-8999-999999999999'
    Update-TestEvidence
    (Get-TestPlan).operations[0].status | Should -BeExactly 'reviewCandidate'
  }
  It 'binds protection and every captured observation into the plan hash' {
    $a=(Get-TestPlan).planHash; $protection.appIds=@('77777777-7777-4777-8777-777777777777'); $b=(Get-TestPlan).planHash
    $a | Should -Not -BeExactly $b
    $evidence.observations[0].observedUtc=$now.AddSeconds(-30).ToString('o'); (Get-TestPlan).planHash | Should -Not -BeExactly $b
  }
  It 'supports only an explicit AllPrincipals OAuth tuple and preserved scope snapshot' {
    Set-TestGrant
    (Get-TestPlan).operations[0].status | Should -BeExactly 'reviewCandidate'
    $prior=Copy-TestValue $record; $prior.operationId='77777777-7777-4777-8777-777777777777'; $prior.key='grant:prior'; $prior.state='deleted'
    $prior.expected.clientId='88888888-8888-4888-8888-888888888888'
    $journal.records=@($record,$prior); Update-TestEvidence
    (Get-TestPlan).operations[0].reason | Should -BeExactly 'repeatedTargetNeedsGenerationContract'
    $prior.state='pending'; $prior.exactIds=@{}; $prior.expected=Copy-TestValue $record.expected
    Update-TestEvidence
    (Get-TestPlan).operations[0].reason | Should -BeExactly 'repeatedTargetNeedsGenerationContract'
    $journal.records=@($record); Update-TestEvidence
    $evidence.observations[0].values.scopes+= 'Mail.Read'; Set-TestGrantInventory
    (Get-TestPlan).operations[0].reason | Should -BeExactly 'concurrentChangeConflict'
    $evidence.observations[0].principalId='77777777-7777-4777-8777-777777777777'; {Get-TestPlan} | Should -Throw '*conflicting principal*'
    $evidence.observations[0].Remove('principalId'); {Get-TestPlan} | Should -Throw '*explicit provider principalId*'
  }
  It 'checks the complete OAuth grant tuple when <relationship> is protected' -ForEach @(
    @{ relationship = 'clientId'; expectedStatus = 'blocked'; expectedReason = 'protectedIdentity' }
    @{ relationship = 'resourceId'; expectedStatus = 'blocked'; expectedReason = 'protectedIdentity' }
    @{ relationship = 'an unrelated principal'; expectedStatus = 'reviewCandidate'; expectedReason = 'capturedAfterStateMatches' }
  ) {
    Set-TestGrant

    $protectedPrincipal = if ($record.expected.ContainsKey($relationship)) {
      $record.expected[$relationship]
    } else { '77777777-7777-4777-8777-777777777777' }
    $protection.servicePrincipalIds = @($protectedPrincipal)
    $original = ConvertTo-Json -InputObject $journal -Depth 16 -Compress
    $plan = Get-TestPlan

    $plan.operations[0].status | Should -BeExactly $expectedStatus
    $plan.operations[0].reason | Should -BeExactly $expectedReason
    $plan.executable | Should -BeFalse
    $plan.authoritativeProviderRead | Should -BeFalse
    foreach ($field in @('mutationAllowed','deletionAllowed','adoptionAllowed')) {
      $plan.operations[0][$field] | Should -BeFalse
    }
    (ConvertTo-Json -InputObject $journal -Depth 16 -Compress) | Should -BeExactly $original
  }

  It 'blocks OAuth review for <case>' -ForEach @(
    @{case='missing list evidence';reason='grantInventoryMissing'}
    @{case='incomplete pages';reason='grantInventoryIncomplete'}
    @{case='a stale list read';reason='grantInventoryStale'}
    @{case='a list read before the checkpoint';reason='grantInventoryPredatesReceipt'}
    @{case='a replacement grant';reason='grantInventoryDisagreesWithExactRead'}
    @{case='a disagreeing scope list';reason='grantInventoryDisagreesWithExactRead'}
    @{case='a missing tuple';reason='grantInventoryDisagreesWithExactRead'}
    @{case='multiple tenant-wide grants';reason='grantInventoryAmbiguous'}
  ) {
    Set-TestGrant
    # An exact read alone can agree with the journal while a second provider
    # surface exposes replication delay, a replacement, or concurrent drift.
    $observation = $evidence.observations[0]
    $inventory = $observation.grantInventory
    switch ($case) {
      'missing list evidence' { $observation.Remove('grantInventory') }
      'incomplete pages' { $inventory.complete = $false }
      'a stale list read' {
        $record.createdUtc = $now.AddMinutes(-22).ToString('o')
        $record.updatedUtc = $now.AddMinutes(-21).ToString('o')
        $inventory.observedUtc = $now.AddMinutes(-20).ToString('o')
        Update-TestEvidence
      }
      'a list read before the checkpoint' { $inventory.observedUtc = $now.AddMinutes(-3).ToString('o') }
      'a replacement grant' { $inventory.entries[0].grantId = 'new-grant-id' }
      'a disagreeing scope list' { $inventory.entries[0].scopes += 'Mail.Read' }
      'a missing tuple' { $inventory.entries = @() }
      'multiple tenant-wide grants' {
        $duplicate = Copy-TestValue $inventory.entries[0]
        $duplicate.grantId = 'another-grant-id'
        $inventory.entries += $duplicate
      }
    }
    $plan = Get-TestPlan
    $plan.operations[0].status | Should -BeExactly 'blocked'
    $plan.operations[0].reason | Should -BeExactly $reason
    $plan.operations[0].mutationAllowed | Should -BeFalse
  }

  It 'preserves principal-specific grants and does not disclose inventory or scope values' {
    Set-TestGrant
    $inventory = $evidence.observations[0].grantInventory
    $principalGrant = Copy-TestValue $inventory.entries[0]
    $principalGrant.grantId = 'principal-only-grant'
    $principalGrant.consentType = 'Principal'
    $principalGrant.principalId = '77777777-7777-4777-8777-777777777777'
    $inventory.entries += $principalGrant
    $plan = Get-TestPlan
    $plan.operations[0].status | Should -BeExactly 'reviewCandidate'
    $plan | ConvertTo-Json -Depth 16 | Should -Not -Match 'opaque-grant-id|principal-only-grant|Group.Read.All'
    $inventory.entries.Count | Should -Be 2
    $inventory.entries[1].principalId | Should -BeExactly $principalGrant.principalId
  }

  It 'classifies an OAuth rerun at beforestate without claiming a restore or changing the receipt' {
    Set-TestGrant
    $evidence.observations[0].values = Copy-TestValue $record.before
    Set-TestGrantInventory
    $original = ConvertTo-Json -InputObject $journal -Depth 16 -Compress
    $plan = Get-TestPlan
    $plan.operations[0].status | Should -BeExactly 'alreadyAtBefore'
    $plan.operations[0].reason | Should -BeExactly 'noWriteNeededNotRestoreProof'
    (Get-TestPlan).planHash | Should -BeExactly $plan.planHash
    (ConvertTo-Json -InputObject $journal -Depth 16 -Compress) | Should -BeExactly $original
  }

  It 'blocks an OAuth reversal that would require an unqualified empty scope update' {
    Set-TestGrant
    $record.before.scopes = @()
    Update-TestEvidence
    (Get-TestPlan).operations[0].reason | Should -BeExactly 'emptyScopeRestoreUnqualified'
    $record.before.scopes = $null
    Update-TestEvidence
    (Get-TestPlan).operations[0].reason | Should -BeExactly 'emptyScopeRestoreUnqualified'
  }

  It 'rejects malformed grant inventory rather than interpreting it as absence' {
    Set-TestGrant
    $inventory = $evidence.observations[0].grantInventory
    $inventory.entries += $inventory.entries[0]
    { Get-TestPlan } | Should -Throw '*duplicate grant IDs*'
    $inventory.entries = @($inventory.entries[0])
    $inventory.entries[0].clientId = '77777777-7777-4777-8777-777777777777'
    { Get-TestPlan } | Should -Throw '*different client identity*'
    $inventory.entries[0].clientId = $record.expected.clientId
    $inventory.entries[0].principalId = '77777777-7777-4777-8777-777777777777'
    { Get-TestPlan } | Should -Throw '*conflicting principal identity*'
  }

  It 'reports EasyAuth <case> without qualifying a provider PUT' -ForEach @(
    @{case='matching after';reason='authWriteBoundaryUnqualified'}
    @{case='matching before';reason='authProjectionMatchesBefore'}
    @{case='unrelated path drift';reason='concurrentChangeConflict'}
    @{case='a protected access group';reason='protectedIdentity'}
    @{case='missing protected group evidence';reason='protectedGroupEvidenceMissing'}
    @{case='a mismatched acknowledged client';reason='recordedAuthClientMismatch'}
  ) {
    Set-TestEasyAuth
    switch ($case) {
      'matching before' { $evidence.observations[0].values = Copy-TestValue $record.before }
      'unrelated path drift' { $evidence.observations[0].values.excludedPaths += '/other' }
      'a protected access group' {
        $protection.groupIds = @('77777777-7777-4777-8777-777777777777')
        $record.before.allowedGroups = @($protection.groupIds[0])
        Update-TestEvidence
      }
      'missing protected group evidence' { $protection.Remove('groupIds') }
      'a mismatched acknowledged client' {
        $record.after.clientId = '77777777-7777-4777-8777-777777777777'
        Update-TestEvidence
      }
    }
    $plan = Get-TestPlan
    $plan.operations[0].status | Should -BeExactly 'blocked'
    $plan.operations[0].reason | Should -BeExactly $reason
    $plan.executable | Should -BeFalse
    $plan.operations[0].mutationAllowed | Should -BeFalse
  }

  It 'rejects an EasyAuth observation for a different slot and rejects unexpected secret fields' {
    Set-TestEasyAuth
    $observation = $evidence.observations[0]
    $path = $observation.authSettingsResourceId
    $observation.authSettingsResourceId = $path.Replace('/staging/', '/production/')
    { Get-TestPlan } | Should -Throw '*exact authsettingsV2*'
    $observation.authSettingsResourceId = $path
    $observation.values.clientSecret = 'synthetic-secret'
    { Get-TestPlan } | Should -Throw '*unsupported field*'
  }

  It 'blocks repeated EasyAuth site generations even when ARM ID casing differs' {
    Set-TestEasyAuth
    $prior = Copy-TestValue $record
    $prior.operationId = '77777777-7777-4777-8777-777777777777'
    $prior.key = 'auth:prior'
    $prior.state = 'deleted'
    $prior.expected.webAppResourceId = $prior.expected.webAppResourceId.Replace('/staging', '/STAGING')
    $prior.exactIds.webAppResourceId = $prior.expected.webAppResourceId
    $journal.records += $prior
    Update-TestEvidence
    (Get-TestPlan).operations[0].reason | Should -BeExactly 'repeatedTargetNeedsGenerationContract'
  }

  It 'does not call provider commands or mutate journal files' {
    $scriptText=Get-Content -LiteralPath (Join-Path $PSScriptRoot '../tooling/Maester-SharedRestorationPlan.psm1') -Raw
    $scriptText | Should -Not -Match '\b(?:Invoke-MgGraphRequest|Invoke-RestMethod|Invoke-WebRequest|Open-MaesterOwnershipJournal|Start-MaesterOwnedOperation|Set-MaesterOwnedOperationState|Set-Content|Out-File)\b'
    $null=Get-TestPlan
  }
}
