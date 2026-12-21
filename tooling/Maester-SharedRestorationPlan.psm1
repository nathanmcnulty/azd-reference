#Requires -Version 7.6
# Pure offline comparison only. Nothing produced here authorizes a provider write.
Set-StrictMode -Version Latest
$script:SharedJournalModule = Import-Module (Join-Path $PSScriptRoot '../components/powershell/maester-azd-hooks/Maester-OwnershipJournal.psm1') -PassThru

function ConvertTo-SharedCanonicalJson {
  param($Value)
  & $script:SharedJournalModule { param($v) ConvertTo-MaesterJournalCanonicalJson $v } $Value
}
function Get-SharedHash {
  param($Value)
  [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes((ConvertTo-SharedCanonicalJson $Value)))).ToLowerInvariant()
}
function Test-SharedCanonicalEquality {
  param($Left, $Right)
  return [string]::Equals((ConvertTo-SharedCanonicalJson $Left),
    (ConvertTo-SharedCanonicalJson $Right), [StringComparison]::Ordinal)
}

function Assert-SharedFieldSet {
  param($Value, [string[]]$Fields, [string[]]$OptionalFields = @())
  if ($Value -isnot [Collections.IDictionary]) { throw 'Shared restoration evidence must be a field map.' }
  $allowed = @($Fields + $OptionalFields)
  foreach ($key in $Value.Keys) {
    if ($key -isnot [string] -or -not $allowed.Contains($key)) { throw 'Shared restoration evidence contains an unsupported field.' }
  }
  foreach ($key in $Fields) {
    if (-not $Value.Contains($key)) { throw "Shared restoration evidence is missing '$key'." }
  }
}
function Assert-SharedTime {
  param($Value)
  $parsed = [DateTimeOffset]::MinValue
  if ($Value -isnot [string] -or -not [DateTimeOffset]::TryParseExact($Value, 'o', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$parsed) -or $parsed.Offset -ne [TimeSpan]::Zero) {
    throw 'Shared restoration evidence requires an exact UTC timestamp.'
  }
  return $parsed
}
function Assert-SharedValueSet {
  param($Values, $Binding, [string]$Kind)
  $fields = switch -CaseSensitive ($Kind) {
    ApplicationConfiguration { 'redirectUris', 'identifierUris', 'groupMembershipClaims', 'enableIdTokenIssuance', 'enableAccessTokenIssuance' }
    WebAppAuthConfiguration { 'enabled', 'issuer', 'allowedAudiences', 'allowedGroups', 'excludedPaths', 'requireAuthentication', 'requireHttps', 'unauthenticatedClientAction', 'defaultProvider', 'tokenStoreEnabled', 'clientId' }
    OAuth2PermissionGrant { 'scopes' }
  }
  $fields = @($fields)
  Assert-SharedFieldSet $Values $fields
  & $script:SharedJournalModule { param($v,$f,$b,$k) Assert-MaesterJournalMetadata $v $f $f $b 'before' $k } $Values $fields $Binding $Kind
  # Legacy journal validation allows absent values. Never equate absent, empty,
  # false or missing fields here; exact comparison is deliberately conservative.
  foreach ($field in $fields) {
    $value = $Values[$field]
    if ($field -cin @('redirectUris','identifierUris','scopes','allowedAudiences','allowedGroups','excludedPaths')) {
      if ($null -ne $value -and $value -isnot [Collections.IList]) { throw 'Shared restoration arrays must be explicit arrays or null.' }
      if ($null -ne $value) {
        $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach ($item in $value) { if ($item -isnot [string] -or -not $seen.Add($item)) { throw 'Shared restoration arrays must contain unique strings.' } }
      }
    } elseif ($field -cin @('enableIdTokenIssuance','enableAccessTokenIssuance','enabled','requireAuthentication','requireHttps','tokenStoreEnabled')) {
      if ($null -ne $value -and $value -isnot [bool]) { throw 'Shared restoration flags must be Boolean or null.' }
    }
  }
}

function Assert-SharedGrantInventory {
  param($Inventory, $Record, $Binding, [DateTimeOffset]$Now)
  Assert-SharedFieldSet $Inventory @('observedUtc','complete','entries')
  if ((Assert-SharedTime $Inventory.observedUtc) -gt $Now) { throw 'Future grant inventory observations are invalid.' }
  if ($Inventory.complete -isnot [bool] -or $Inventory.entries -isnot [Collections.IList] -or $Inventory.entries.Count -gt 512) {
    throw 'Grant inventory requires a Boolean completion marker and a bounded entry array.'
  }
  $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
  foreach ($entry in $Inventory.entries) {
    $fields = @('grantId','clientId','resourceId','consentType','principalId','scopes')
    Assert-SharedFieldSet $entry $fields
    $identity = @{grantId=$entry.grantId;clientId=$entry.clientId;resourceId=$entry.resourceId;consentType=$entry.consentType}
    & $script:SharedJournalModule { param($v,$b) Assert-MaesterJournalMetadata $v @($v.Keys) @($v.Keys) $b 'expected' 'OAuth2PermissionGrant' } $identity $Binding
    if ($entry.clientId -cne $Record.expected.clientId) { throw 'Grant inventory contains a different client identity.' }
    if (-not $seen.Add($entry.grantId)) { throw 'Grant inventory contains duplicate grant IDs.' }
    if ($entry.consentType -ceq 'AllPrincipals') {
      if ($null -ne $entry.principalId) { throw 'AllPrincipals inventory entry has a conflicting principal identity.' }
    } else {
      & $script:SharedJournalModule { param($v) Assert-MaesterJournalGuid $v } $entry.principalId
    }
    Assert-SharedValueSet @{scopes=$entry.scopes} $Binding 'OAuth2PermissionGrant'
  }
}

function Get-SharedGrantInventoryConflict {
  param($Observation, $Record, [DateTimeOffset]$Now, [int]$MaximumAgeSeconds)
  if (-not $Observation.Contains('grantInventory')) { return 'grantInventoryMissing' }
  $inventory = $Observation.grantInventory
  if (-not $inventory.complete) { return 'grantInventoryIncomplete' }
  $inventoryTime = Assert-SharedTime $inventory.observedUtc
  if ($inventoryTime -lt (Assert-SharedTime $Record.updatedUtc)) { return 'grantInventoryPredatesReceipt' }
  if (($Now - $inventoryTime).TotalSeconds -gt $MaximumAgeSeconds) { return 'grantInventoryStale' }
  $tupleEntries = @($inventory.entries | Where-Object {
    $_.resourceId -ceq $Record.expected.resourceId -and $_.consentType -ceq 'AllPrincipals'
  })
  if ($tupleEntries.Count -gt 1) { return 'grantInventoryAmbiguous' }
  if ($tupleEntries.Count -ne 1 -or $tupleEntries[0].grantId -cne $Record.exactIds.grantId -or
      -not (Test-SharedCanonicalEquality $tupleEntries[0].scopes $Observation.values.scopes)) {
    return 'grantInventoryDisagreesWithExactRead'
  }
  return ''
}

function Get-MaesterSharedRestorationPlan {
  [CmdletBinding()]
  param(
    [Parameter(Mandatory)][Collections.IDictionary]$Journal,
    [Parameter(Mandatory)][Collections.IDictionary]$Binding,
    [Parameter(Mandatory)][Collections.IDictionary]$Evidence,
    [Parameter(Mandatory)][Collections.IDictionary]$Protection,
    [ValidateRange(1,3600)][int]$MaximumAgeSeconds = 900,
    [DateTimeOffset]$Now = [DateTimeOffset]::UtcNow
  )
  $ErrorActionPreference = 'Stop'
  # Validate without opening a journal session or creating lock/checkpoint files.
  if (-not $Journal.Contains('schemaVersion') -or $Journal.schemaVersion -isnot [string] -or
      -not [string]::Equals($Journal.schemaVersion, '1.0', [StringComparison]::Ordinal)) {
    throw 'Unsupported ownership journal schema version.'
  }
  & $script:SharedJournalModule { param($j,$b) Assert-MaesterJournalDocument $j $b } $Journal $Binding
  if (-not (Test-SharedCanonicalEquality $Journal.binding $Binding)) {
    throw 'Ownership journal binding does not match the exact selected deployment.'
  }
  Assert-SharedFieldSet $Protection @('applicationObjectIds','appIds','servicePrincipalIds') @('groupIds')
  foreach ($field in $Protection.Keys) {
    if ($Protection[$field] -isnot [Collections.IList] -or $Protection[$field].Count -gt 128) { throw 'Protected identities must be bounded explicit arrays.' }
    foreach ($id in $Protection[$field]) { & $script:SharedJournalModule { param($v) Assert-MaesterJournalGuid $v } $id }
  }
  Assert-SharedFieldSet $Evidence @('schemaVersion','binding','journalHash','observations')
  if ($Evidence.schemaVersion -isnot [string] -or
      -not [string]::Equals($Evidence.schemaVersion, '1.0', [StringComparison]::Ordinal) -or
      -not (Test-SharedCanonicalEquality $Evidence.binding $Binding)) {
    throw 'Shared restoration evidence has a different schema or binding.'
  }
  if ($Evidence.journalHash -isnot [string] -or $Evidence.journalHash -cnotmatch '\A[0-9a-f]{64}\z' -or
      -not [string]::Equals($Evidence.journalHash, (Get-SharedHash $Journal), [StringComparison]::Ordinal)) {
    throw 'Shared restoration evidence does not bind the exact journal.'
  }
  if ($Evidence.observations -isnot [Collections.IList] -or $Evidence.observations.Count -gt 512) { throw 'Shared restoration observations must be a bounded array.' }
  if ([Text.Encoding]::UTF8.GetByteCount((ConvertTo-SharedCanonicalJson $Evidence)) -gt 1048576) { throw 'Shared restoration evidence exceeds its size limit.' }
  $supportedKinds = @('ApplicationConfiguration','OAuth2PermissionGrant','WebAppAuthConfiguration')
  $observations = @{}
  foreach ($observation in $Evidence.observations) {
    Assert-SharedFieldSet $observation @('operationId','observedUtc','state','expected','exactIds','values') @('principalId','grantInventory','authSettingsResourceId')
    & $script:SharedJournalModule { param($v) Assert-MaesterJournalGuid $v } $observation.operationId
    if ($observations.ContainsKey($observation.operationId)) { throw 'Duplicate shared restoration observations are ambiguous.' }
    $record = @($Journal.records | Where-Object operationId -CEQ $observation.operationId)
    if ($record.Count -ne 1 -or -not $supportedKinds.Contains($record[0].kind) -or
        $record[0].ownership -isnot [string] -or
        -not [string]::Equals($record[0].ownership, 'Mutation', [StringComparison]::Ordinal)) {
      throw 'Observation does not name one supported shared mutation.'
    }
    $record = $record[0]
    if ($record.kind -ceq 'OAuth2PermissionGrant') {
      if (-not $observation.Contains('principalId')) { throw 'OAuth observations require the explicit provider principalId, including null.' }
      if ($record.expected.consentType -ceq 'AllPrincipals' -and $null -ne $observation.principalId) { throw 'AllPrincipals observation has a conflicting principal identity.' }
      if ($observation.Contains('grantInventory')) { Assert-SharedGrantInventory $observation.grantInventory $record $Binding $Now }
    } elseif ($observation.Contains('principalId') -or $observation.Contains('grantInventory')) {
      throw 'Only OAuth observations can include grant evidence.'
    }
    if ($record.kind -ceq 'WebAppAuthConfiguration') {
      $site = $record.expected.webAppResourceId
      $sitePattern = '\A' + [regex]::Escape($Binding.resourceGroupId) + '/providers/Microsoft\.Web/sites/[A-Za-z0-9-]+(?:/slots/[A-Za-z0-9-]+)?\z'
      if ($site -cnotmatch $sitePattern -or -not $observation.Contains('authSettingsResourceId') -or
          $observation.authSettingsResourceId -isnot [string] -or $observation.authSettingsResourceId -cne "$site/config/authsettingsV2") {
        throw 'EasyAuth observation must bind the exact authsettingsV2 resource of the selected site or slot.'
      }
    } elseif ($observation.Contains('authSettingsResourceId')) { throw 'Only EasyAuth observations can include an auth settings identity.' }
    if (-not (Test-SharedCanonicalEquality $observation.expected $record.expected) -or
        -not (Test-SharedCanonicalEquality $observation.exactIds $record.exactIds)) {
      throw 'Observed provider identity differs from the exact receipt.'
    }
    if ($observation.state -isnot [string] -or -not @('present','absent','unknown').Contains($observation.state)) {
      throw 'Unsupported shared restoration observation state.'
    }
    $observed = Assert-SharedTime $observation.observedUtc
    if ($observed -gt $Now) { throw 'Future shared restoration observations are invalid.' }
    if ($observation.state -ceq 'present') { Assert-SharedValueSet $observation.values $Binding $record.kind }
    elseif ($observation.values -isnot [Collections.IDictionary] -or $observation.values.Count -ne 0) { throw 'Unavailable observations cannot carry provider values.' }
    $observations[$observation.operationId] = $observation
  }
  $results = [Collections.Generic.List[object]]::new()
  foreach ($record in $Journal.records) {
    if ($record.ownership -isnot [string] -or
        -not [string]::Equals($record.ownership, 'Mutation', [StringComparison]::Ordinal) -or
        $null -ne $record.coveredByOperationId) { continue }
    $reason = ''; $status = 'blocked'
    if (-not $supportedKinds.Contains($record.kind)) { $reason = 'unsupportedKind' }
    elseif ($record.state -isnot [string] -or
        -not [string]::Equals($record.state, 'applied', [StringComparison]::Ordinal)) { $reason = 'receiptNotApplied' }
    elseif ($record.kind -ceq 'OAuth2PermissionGrant' -and
        (-not [string]::Equals($record.expected.consentType, 'AllPrincipals', [StringComparison]::Ordinal) -or
          $record.expected.Contains('principalId'))) { $reason = 'principalConsentUnsupported' }
    else {
      # Any repeated target is a generation boundary, even if earlier records are
      # terminal or have different keys. Never infer an undo chain by timestamps.
      $sameTarget = @($Journal.records | Where-Object {
        $other = $_
        if ($other.kind -cne $record.kind) { return $false }
        if ($record.kind -ceq 'ApplicationConfiguration') {
          # Either immutable application identity overlapping is enough to block:
          # contradictory object/app pairs are not independent generations.
          return $other.expected.applicationObjectId -ceq $record.expected.applicationObjectId -or $other.expected.appId -ceq $record.expected.appId
        }
        if ($record.kind -ceq 'WebAppAuthConfiguration') {
          # ARM addresses are case insensitive. A casing change cannot hide overlapping history.
          return [string]::Equals($other.expected.webAppResourceId, $record.expected.webAppResourceId, [StringComparison]::OrdinalIgnoreCase)
        }
        # A grant ID cannot safely be assigned two different tuples. Conversely,
        # repeated tuples with different grant IDs still require reconciliation.
        return ($other.exactIds.Contains('grantId') -and $other.exactIds['grantId'] -ceq $record.exactIds['grantId']) -or (
          $other.expected.clientId -ceq $record.expected.clientId -and
          $other.expected.resourceId -ceq $record.expected.resourceId -and
          $other.expected.consentType -ceq $record.expected.consentType)
      })
      # Both sides of an OAuth grant are service-principal identities.
      $protected = $false
      foreach ($values in @($record.expected,$record.exactIds)) {
        foreach ($field in @('appId','applicationObjectId','servicePrincipalId','clientId','resourceId')) {
          if (-not $values.Contains($field)) { continue }
          $id = $values[$field]
          if ($id -ceq $Binding.setupClientId -or $id -cin $Protection.appIds -or $id -cin $Protection.applicationObjectIds -or $id -cin $Protection.servicePrincipalIds) { $protected = $true }
        }
      }
      if ($protected) { $reason = 'protectedIdentity' }
      elseif ($sameTarget.Count -ne 1) { $reason = 'repeatedTargetNeedsGenerationContract' }
      elseif (-not $observations.ContainsKey($record.operationId)) { $reason = 'observationMissing' }
      else {
        Assert-SharedValueSet $record.before $Binding $record.kind
        Assert-SharedValueSet $record.after $Binding $record.kind
        $observation = $observations[$record.operationId]
        $updated = Assert-SharedTime $record.updatedUtc
        $created = Assert-SharedTime $record.createdUtc
        $observed = Assert-SharedTime $observation.observedUtc
        if ($created -gt $updated -or $updated -gt $observed) { $reason = 'observationPredatesReceipt' }
        elseif (($Now - $observed).TotalSeconds -gt $MaximumAgeSeconds) { $reason = 'observationStale' }
        elseif ($observation.state -ceq 'absent') { $reason = 'targetAbsentNotRestored' }
        elseif ($observation.state -ceq 'unknown') { $reason = 'currentStateUnknown' }
        else {
          if ($record.kind -ceq 'WebAppAuthConfiguration') {
            if (-not $Protection.Contains('groupIds')) { $reason = 'protectedGroupEvidenceMissing' }
            elseif ($record.after.clientId -cne $record.expected.appId) { $reason = 'recordedAuthClientMismatch' }
            else {
              foreach ($snapshot in @($record.before, $record.after, $observation.values)) {
                if ($snapshot.clientId -ceq $Binding.setupClientId -or $snapshot.clientId -cin $Protection.appIds -or
                    @($snapshot.allowedGroups | Where-Object { $_ -cin $Protection.groupIds }).Count -gt 0) {
                  $reason = 'protectedIdentity'
                  break
                }
              }
            }
          } elseif ($record.kind -ceq 'OAuth2PermissionGrant') {
            $reason = Get-SharedGrantInventoryConflict $observation $record $Now $MaximumAgeSeconds
          }
          $before = ConvertTo-SharedCanonicalJson $record.before
          $after = ConvertTo-SharedCanonicalJson $record.after
          $current = ConvertTo-SharedCanonicalJson $observation.values
          if (-not $reason) {
            $matchesBefore = [string]::Equals($current, $before, [StringComparison]::Ordinal)
            $matchesAfter = [string]::Equals($current, $after, [StringComparison]::Ordinal)
            if ($record.kind -ceq 'WebAppAuthConfiguration' -and ($matchesBefore -or $matchesAfter)) {
              # A safe journal projection cannot describe the full provider PUT body.
              $reason = if ($matchesBefore) { 'authProjectionMatchesBefore' } else { 'authWriteBoundaryUnqualified' }
            } elseif ($matchesBefore) { $status = 'alreadyAtBefore'; $reason = 'noWriteNeededNotRestoreProof' }
            elseif ($matchesAfter -and $record.kind -ceq 'OAuth2PermissionGrant' -and
                ($null -eq $record.before.scopes -or $record.before.scopes.Count -eq 0)) { $reason = 'emptyScopeRestoreUnqualified' }
            elseif ($matchesAfter) { $status = 'reviewCandidate'; $reason = 'capturedAfterStateMatches' }
            else { $reason = 'concurrentChangeConflict' }
          }
        }
      }
    }
    $results.Add([ordered]@{
      operationId = $record.operationId; kind = $record.kind; status = $status; reason = $reason
      mutationAllowed = $false; deletionAllowed = $false; adoptionAllowed = $false
    })
  }
  $projection = [ordered]@{
    schemaVersion = '1.0'; journalHash = $Evidence.journalHash
    evidenceHash = Get-SharedHash $Evidence; protectionHash = Get-SharedHash $Protection
    observationMaximumAgeSeconds = $MaximumAgeSeconds; evaluatedUtc = $Now.ToUniversalTime().ToString('o')
    authoritativeProviderRead = $false; executable = $false; operations = @($results.ToArray())
  }
  $projection.planHash = Get-SharedHash $projection
  return [pscustomobject]$projection
}
Export-ModuleMember -Function Get-MaesterSharedRestorationPlan
