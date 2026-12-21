BeforeAll {
  $modulePath = Join-Path $PSScriptRoot '../components/powershell/maester-azd-hooks/Maester-OwnershipJournal.psm1'
  Import-Module $modulePath -Force
}

AfterAll { Remove-Module Maester-OwnershipJournal -Force -ErrorAction SilentlyContinue }

Describe 'Durable environment-bound Maester ownership journal' {
  BeforeEach {
    $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
    [IO.Directory]::CreateDirectory($root) | Out-Null
    $binding = @{
      environmentName = 'journal-test'
      tenantId = '11111111-1111-4111-8111-111111111111'
      subscriptionId = '22222222-2222-4222-8222-222222222222'
      solutionName = 'maester'
      resourceGroupId = '/subscriptions/22222222-2222-4222-8222-222222222222/resourceGroups/maester-journal-test'
      setupClientId = '33333333-3333-4333-8333-333333333333'
    }
    $expected = @{
      principalId = '44444444-4444-4444-8444-444444444444'
      resourceId = '55555555-5555-4555-8555-555555555555'
      appRoleId = '66666666-6666-4666-8666-666666666666'
    }
    $parameters = @{ Key = 'graph-role:principal:resource:role'; Kind = 'GraphAppRoleAssignment'; PlanHash = 'a' * 64; Ownership = 'Created'; Expected = $expected }
    $path = Join-Path $root '.azure/journal-test/maester-setup-ownership.json'
    $session = $null
  }

  AfterEach { if ($null -ne $session) { $session.Dispose() } }
  It 'hashes the same captured bytes that it parses even if the path later changes' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $null = Start-MaesterOwnedOperation -Session $session @parameters
    $original = (Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant()
    Mock ConvertFrom-MaesterJournalSnapshot -ModuleName Maester-OwnershipJournal {
      $captured = ConvertFrom-Json -InputObject $json -AsHashtable
      [IO.File]::WriteAllText($path, '{"records":[]}')
      return $captured
    }
    $snapshot = Get-MaesterOwnershipJournal -Session $session -IncludeSnapshotDigest
    (Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant() | Should -Not -BeExactly $original
    $snapshot.SnapshotSha256 | Should -BeExactly $original
    $snapshot.Journal.records.Count | Should -Be 1
    $snapshot.Journal.records[0].state | Should -BeExactly 'pending'
  }

  It 'preserves uncertain setup evidence and verifies the original setup client' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $empty = [IO.File]::ReadAllBytes($path)
    (Get-MaesterJournalRecoveryReview $empty $binding).Reason | Should -BeExactly 'RequiresExternalVerification'
    Start-MaesterOwnedOperation -Session $session @parameters | Out-Null
    $snapshot = [IO.File]::ReadAllBytes($path)
    $digest = (Get-FileHash -LiteralPath $path).Hash
    foreach ($attempt in 1..2) {
      $review = Get-MaesterJournalRecoveryReview $snapshot $binding
      $review.Reason | Should -BeExactly 'UncertainOperation'
      $review.Status | Should -BeExactly 'Blocked'
      $review.SnapshotSha256 | Should -Be $digest
    }
    $binding.setupClientId = [guid]::NewGuid().ToString()
    (Get-MaesterJournalRecoveryReview $snapshot $binding).Reason | Should -BeExactly 'InvalidOrMismatchedJournal'
    (Get-FileHash -LiteralPath $path).Hash | Should -Be $digest
  }


  It 'creates only the fixed selected-environment file and reopens persisted entries' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    [IO.File]::Exists($path) | Should -BeTrue
    $operation = Start-MaesterOwnedOperation -Session $session @parameters
    (Get-MaesterOwnershipJournal $session).records[0].state | Should -BeExactly 'pending'
    Complete-MaesterOwnedOperation -Session $session -OperationId $operation.operationId -ExactIds @{ assignmentId = 'opaque_response-123' } | Out-Null
    $session.Dispose()
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding -RequireExisting
    $journal = Get-MaesterOwnershipJournal $session
    $journal.records.Count | Should -Be 1
    $journal.records[0].exactIds.assignmentId | Should -BeExactly 'opaque_response-123'
    $journal.records[0].state | Should -BeExactly 'applied'
  }

  It 'normalizes GUID casing without changing exact provider IDs or names' {
    $binding.tenantId = 'ABCDEFAB-1111-4111-8111-111111111111'
    $expected.principalId = 'ABCDEFAB-4444-4444-8444-444444444444'
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $operation = Start-MaesterOwnedOperation -Session $session @parameters
    Complete-MaesterOwnedOperation -Session $session -OperationId $operation.operationId -ExactIds @{ assignmentId = 'ABCD_opaque-CaSe' } | Out-Null
    $journal = Get-MaesterOwnershipJournal $session
    $journal.binding.tenantId | Should -BeExactly 'abcdefab-1111-4111-8111-111111111111'
    $journal.records[0].expected.principalId | Should -BeExactly 'abcdefab-4444-4444-8444-444444444444'
    $journal.records[0].exactIds.assignmentId | Should -BeExactly 'ABCD_opaque-CaSe'
  }

  It 'preserves earlier receipts and byte-identical no-op reads and reopen' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $first = Start-MaesterOwnedOperation -Session $session @parameters
    Complete-MaesterOwnedOperation -Session $session -OperationId $first.operationId -ExactIds @{ assignmentId = 'first-id' } | Out-Null
    $before = [IO.File]::ReadAllText($path)
    Get-MaesterOwnershipJournal $session | Out-Null
    $session.Dispose()
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    [IO.File]::ReadAllText($path) | Should -BeExactly $before
    $parameters.Key = 'graph-role:other'
    $expected.appRoleId = '77777777-7777-4777-8777-777777777777'
    Start-MaesterOwnedOperation -Session $session @parameters | Out-Null
    $journal = Get-MaesterOwnershipJournal $session
    $journal.records.Count | Should -Be 2
    $journal.records[0].exactIds.assignmentId | Should -BeExactly 'first-id'
  }

  It 'keeps caller mutations from changing captured binding or durable metadata' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $record = Start-MaesterOwnedOperation -Session $session @parameters
    $binding.setupClientId = $expected.principalId
    $record.expected.principalId = $expected.resourceId
    $expected.principalId = $expected.resourceId
    $journal = Get-MaesterOwnershipJournal $session
    $journal.binding.setupClientId | Should -BeExactly '33333333-3333-4333-8333-333333333333'
    $journal.records[0].expected.principalId | Should -BeExactly '44444444-4444-4444-8444-444444444444'
  }

  It 'fails closed on a different <Field> binding' -ForEach @(
    @{ Field = 'tenantId'; Value = '77777777-7777-4777-8777-777777777777' }
    @{ Field = 'subscriptionId'; Value = '77777777-7777-4777-8777-777777777777' }
    @{ Field = 'setupClientId'; Value = '77777777-7777-4777-8777-777777777777' }
    @{ Field = 'solutionName'; Value = 'another-solution' }
    @{ Field = 'resourceGroupId'; Value = '/subscriptions/22222222-2222-4222-8222-222222222222/resourceGroups/other' }
  ) {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $session.Dispose()
    $binding[$Field] = $Value
    { Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding } | Should -Throw '*binding*'
  }

  It 'does not initialize a missing journal for cleanup' {
    { Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding -RequireExisting } | Should -Throw '*missing*'
    [IO.File]::Exists($path) | Should -BeFalse
  }

  It 'rejects environment traversal and a mismatched ARM resource-group binding' {
    $binding.environmentName = '../other'
    { Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding } | Should -Throw '*unsafe*'
    $binding.environmentName = 'journal-test'
    $binding.resourceGroupId = '/subscriptions/77777777-7777-4777-8777-777777777777/resourceGroups/other'
    { Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding } | Should -Throw '*subscription*'
    { Open-MaesterOwnershipJournal -ProjectRoot "$root/../$([IO.Path]::GetFileName($root))" -Binding $binding } | Should -Throw
  }

  It 'rejects symbolic links rather than following them to another environment' {
    $target = Join-Path $root 'foreign'
    [IO.Directory]::CreateDirectory($target) | Out-Null
    [IO.Directory]::CreateSymbolicLink((Join-Path $root '.azure'), $target) | Out-Null
    { Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding } | Should -Throw '*reparse*'
    @(Get-ChildItem $target -Force).Count | Should -Be 0
  }

  It 'rejects unsupported schema, unknown fields, duplicate JSON keys and oversized files' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $original = [IO.File]::ReadAllText($path)
    [IO.File]::WriteAllText($path, $original.Replace('"schemaVersion":"1.0"', '"schemaVersion":"9.0"'))
    { Get-MaesterOwnershipJournal $session } | Should -Throw '*schema*'
    [IO.File]::WriteAllText($path, $original.Replace('"schemaVersion":"1.0"', '"schemaVersion":"1.0","token":"secret"'))
    { Get-MaesterOwnershipJournal $session } | Should -Throw '*unsupported field*'
    [IO.File]::WriteAllText($path, $original.Replace('"schemaVersion":"1.0"', '"schemaVersion":"1.0","schemaVersion":"1.0"'))
    { Get-MaesterOwnershipJournal $session } | Should -Throw '*duplicate*'
    [IO.File]::WriteAllText($path, (' ' * (2MB + 1)))
    { Get-MaesterOwnershipJournal $session } | Should -Throw '*size*'
  }

  It 'rejects noncanonical journal wire evidence <Case> through open and read' -ForEach @(
    @{ Case = 'array wrapped root'; Error = '*JSON object*' }
    @{ Case = 'empty schema array'; Error = '*schema version*' }
    @{ Case = 'singleton schema array'; Error = '*schema version*' }
    @{ Case = 'culture-equivalent schema'; Error = '*schema version*' }
    @{ Case = 'culture-equivalent project binding'; Error = '*binding does not match*' }
    @{ Case = 'culture-equivalent record state'; Error = '*ownership or state*' }
    @{ Case = 'culture-equivalent record ownership'; Error = '*ownership or state*' }
  ) {
    $binding.projectName = 'Project'
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    Start-MaesterOwnedOperation -Session $session @parameters | Out-Null
    $wire = [IO.File]::ReadAllText($path)
    switch ($Case) {
      'array wrapped root' { $wire = '[' + $wire + ']' }
      'empty schema array' { $wire = $wire.Replace('"schemaVersion":"1.0"', '"schemaVersion":[]') }
      'singleton schema array' { $wire = $wire.Replace('"schemaVersion":"1.0"', '"schemaVersion":["1.0"]') }
      'culture-equivalent schema' { $wire = $wire.Replace('"schemaVersion":"1.0"', '"schemaVersion":"1\u00ad.0"') }
      'culture-equivalent project binding' { $wire = $wire.Replace('"projectName":"Project"', '"projectName":"Pro\u00adject"') }
      'culture-equivalent record state' { $wire = $wire.Replace('"state":"pending"', '"state":"pen\u00adding"') }
      'culture-equivalent record ownership' { $wire = $wire.Replace('"ownership":"Created"', '"ownership":"Cre\u00adated"') }
    }
    [IO.File]::WriteAllText($path, $wire)

    { Get-MaesterOwnershipJournal $session } | Should -Throw $Error
    $session.Dispose()
    { $reopened = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding -RequireExisting; $reopened.Dispose() } |
      Should -Throw $Error
    [IO.File]::ReadAllText($path) | Should -BeExactly $wire
  }

  It 'rejects noncanonical serialized <Field> without rewriting the journal' -ForEach @(
    @{ Field = 'operation key'; Old = '"key":"graph-role:principal:resource:role"'; New = '"key":"graph-role:principal:resource:role\n"'; Error = '*operation key*' }
    @{ Field = 'plan hash'; Old = '"planHash":"' + ('a' * 64) + '"'; New = '"planHash":"' + ('a' * 64) + '\n"'; Error = '*plan hash*' }
    @{ Field = 'principal GUID'; Old = '"principalId":"44444444-4444-4444-8444-444444444444"'; New = '"principalId":"44444444-4444-4444-8444-444444444444\n"'; Error = '*GUID*' }
    @{ Field = 'opaque provider ID'; Old = '"assignmentId":"case-Sensitive"'; New = '"assignmentId":"case-Sensitive\n"'; Error = '*opaque provider ID*' }
    @{ Field = 'optional key spelling'; Old = '"roleValue":"Synthetic.Read"'; New = '"role\u00adValue":"Synthetic.Read"'; Error = '*unsupported field*' }
    @{ Field = 'environment name'; Old = '"environmentName":"journal-test"'; New = '"environmentName":"journal-test\n"'; Error = '*unsafe environmentName*' }
  ) {
    $expected.roleValue = 'Synthetic.Read'
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $operation = Start-MaesterOwnedOperation -Session $session @parameters
    Complete-MaesterOwnedOperation -Session $session -OperationId $operation.operationId -ExactIds @{ assignmentId = 'case-Sensitive' } | Out-Null
    $original = [IO.File]::ReadAllText($path)
    $original | Should -BeLike ('*' + $Old + '*')
    $wire = $original.Replace($Old, $New)
    [IO.File]::WriteAllText($path, $wire)

    { Get-MaesterOwnershipJournal $session } | Should -Throw $Error
    $session.Dispose()
    { $reopened = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding -RequireExisting; $reopened.Dispose() } |
      Should -Throw $Error
    [IO.File]::ReadAllText($path) | Should -BeExactly $wire
  }

  It 'rejects credential fields and unexpected nested metadata before pending is persisted' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $original = [IO.File]::ReadAllText($path)
    $expected.accessToken = 'not-a-real-token'
    { Start-MaesterOwnedOperation -Session $session @parameters } | Should -Throw '*unsupported field*'
    $expected.Remove('accessToken')
    $expected.principalId = @{ value = 'nested-credential' }
    { Start-MaesterOwnedOperation -Session $session @parameters } | Should -Throw '*GUID*'
    [IO.File]::ReadAllText($path) | Should -BeExactly $original
  }

  It 'blocks pending replay by key and by exact tuple under another key' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    Start-MaesterOwnedOperation -Session $session @parameters | Out-Null
    { Start-MaesterOwnedOperation -Session $session @parameters } | Should -Throw '*do not repeat*'
    $parameters.Key = 'a-different-key'
    { Start-MaesterOwnedOperation -Session $session @parameters } | Should -Throw '*same active*'
    $expected.roleValue = 'Different.Optional.Label'
    { Start-MaesterOwnedOperation -Session $session @parameters } | Should -Throw '*same active*'
    (Get-MaesterOwnershipJournal $session).records.Count | Should -Be 1
  }

  It 'holds an exclusive lifecycle lock until disposed and rejects a closed session' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    { Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding -LockTimeoutMilliseconds 20 } | Should -Throw '*lifecycle lock*'
    $session.Dispose()
    { Get-MaesterOwnershipJournal $session } | Should -Throw '*open ownership journal session*'
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding -LockTimeoutMilliseconds 20
    (Get-MaesterOwnershipJournal $session).records.Count | Should -Be 0
  }

  It 'preserves old bytes if pending persistence fails before the remote write' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $original = [IO.File]::ReadAllText($path)
    Mock -ModuleName Maester-OwnershipJournal Move-MaesterJournalCheckpoint { throw 'injected checkpoint failure' }
    $remoteCalled = $false
    { Start-MaesterOwnedOperation -Session $session @parameters; $remoteCalled = $true } | Should -Throw '*injected*'
    $remoteCalled | Should -BeFalse
    [IO.File]::ReadAllText($path) | Should -BeExactly $original
    @(Get-ChildItem ([IO.Path]::GetDirectoryName($path)) -Filter '*.tmp').Count | Should -Be 0
  }

  It 'retains pending intent and earlier applied entries if response checkpoint fails' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $first = Start-MaesterOwnedOperation -Session $session @parameters
    Complete-MaesterOwnedOperation -Session $session -OperationId $first.operationId -ExactIds @{ assignmentId = 'first-id' } | Out-Null
    $parameters.Key = 'second-key'; $expected.appRoleId = '77777777-7777-4777-8777-777777777777'
    $second = Start-MaesterOwnedOperation -Session $session @parameters
    $before = [IO.File]::ReadAllText($path)
    Mock -ModuleName Maester-OwnershipJournal Move-MaesterJournalCheckpoint { throw 'injected checkpoint failure' }
    { Complete-MaesterOwnedOperation -Session $session -OperationId $second.operationId -ExactIds @{ assignmentId = 'second-id' } } | Should -Throw '*injected*'
    [IO.File]::ReadAllText($path) | Should -BeExactly $before
    $journal = Get-MaesterOwnershipJournal $session
    $journal.records[0].state | Should -BeExactly 'applied'
    $journal.records[1].state | Should -BeExactly 'pending'
    { Start-MaesterOwnedOperation -Session $session @parameters } | Should -Throw '*do not repeat*'
  }

  It 'retains a completed checkpoint even when the process sees failure after atomic rename' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $operation = Start-MaesterOwnedOperation -Session $session @parameters
    Mock -ModuleName Maester-OwnershipJournal Move-MaesterJournalCheckpoint {
      param($Source, $Destination)
      [IO.File]::Move($Source, $Destination, $true)
      throw 'injected failure after rename'
    }
    { Complete-MaesterOwnedOperation -Session $session -OperationId $operation.operationId -ExactIds @{ assignmentId = 'response-id' } } | Should -Throw '*after rename*'
    (Get-MaesterOwnershipJournal $session).records[0].exactIds.assignmentId | Should -BeExactly 'response-id'
    { Start-MaesterOwnedOperation -Session $session @parameters } | Should -Throw '*do not repeat*'
  }

  It 'requires deleting checkpoint before deleted and retains terminal receipts' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $operation = Start-MaesterOwnedOperation -Session $session @parameters
    { Set-MaesterOwnedOperationState -Session $session -OperationId $operation.operationId -State deleting } | Should -Throw '*transition*'
    Complete-MaesterOwnedOperation -Session $session -OperationId $operation.operationId -ExactIds @{ assignmentId = 'id' } | Out-Null
    { Set-MaesterOwnedOperationState -Session $session -OperationId $operation.operationId -State deleted } | Should -Throw '*transition*'
    Set-MaesterOwnedOperationState -Session $session -OperationId $operation.operationId -State deleting | Out-Null
    (Get-MaesterOwnershipJournal $session).records[0].state | Should -BeExactly 'deleting'
    Set-MaesterOwnedOperationState -Session $session -OperationId $operation.operationId -State deleted | Out-Null
    $journal = Get-MaesterOwnershipJournal $session
    $journal.records.Count | Should -Be 1
    $journal.records[0].state | Should -BeExactly 'deleted'
    $journal.records[0].exactIds.assignmentId | Should -BeExactly 'id'
  }

  It 'persists unresolved conflicts without promoting unknown writes to applied' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $operation = Start-MaesterOwnedOperation -Session $session @parameters
    Set-MaesterOwnedOperationState -Session $session -OperationId $operation.operationId -State conflict | Out-Null
    { Complete-MaesterOwnedOperation -Session $session -OperationId $operation.operationId -ExactIds @{ assignmentId = 'guessed-id' } } | Should -Throw '*original pending*'
    { Set-MaesterOwnedOperationState -Session $session -OperationId $operation.operationId -State deleted } | Should -Throw '*transition*'
    (Get-MaesterOwnershipJournal $session).records[0].state | Should -BeExactly 'conflict'
  }

  It 'rejects malformed opaque response IDs and preserves pending intent' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $operation = Start-MaesterOwnedOperation -Session $session @parameters
    foreach ($id in @('../another', 'id?token=secret', 'id%2Fnext', 'id/next')) {
      { Complete-MaesterOwnedOperation -Session $session -OperationId $operation.operationId -ExactIds @{ assignmentId = $id } } | Should -Throw '*opaque*'
    }
    (Get-MaesterOwnershipJournal $session).records[0].state | Should -BeExactly 'pending'
  }

  It 'protects the original setup client and accepts only allowlisted mutation snapshots' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $mutation = @{ Session = $session; Key = 'app-mutation'; Kind = 'ApplicationConfiguration'; Ownership = 'Mutation'; PlanHash = 'b' * 64; Expected = @{ applicationObjectId = $expected.principalId; appId = $binding.setupClientId }; Before = @{ groupMembershipClaims = $null }; After = @{ groupMembershipClaims = 'SecurityGroup' } }
    { Start-MaesterOwnedOperation @mutation } | Should -Throw '*protected setup client*'
    $mutation.Expected.appId = $expected.resourceId
    $operation = Start-MaesterOwnedOperation @mutation
    Complete-MaesterOwnedOperation -Session $session -OperationId $operation.operationId -ExactIds @{ applicationObjectId = $expected.principalId } | Out-Null
    (Get-MaesterOwnershipJournal $session).records[0].before.groupMembershipClaims | Should -BeNullOrEmpty
  }

  It 'supports explicit foreign subscription grants while binding exact assignment IDs to scope' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $scope = '/subscriptions/77777777-7777-4777-8777-777777777777'
    $id = "$scope/providers/Microsoft.Authorization/roleAssignments/88888888-8888-4888-8888-888888888888"
    $azure = @{ Session = $session; Key = 'azure-role'; Kind = 'AzureRoleAssignment'; Ownership = 'Created'; PlanHash = 'c' * 64; Expected = @{ principalId = $expected.principalId; scope = $scope; roleDefinitionId = "$scope/providers/Microsoft.Authorization/roleDefinitions/99999999-9999-4999-8999-999999999999"; roleAssignmentId = $id } }
    $operation = Start-MaesterOwnedOperation @azure
    Complete-MaesterOwnedOperation -Session $session -OperationId $operation.operationId -ExactIds @{ roleAssignmentId = $id } | Out-Null
    (Get-MaesterOwnershipJournal $session).records[0].exactIds.roleAssignmentId | Should -BeExactly $id
    $azure.Key = 'wrong-scope'
    $azure.Expected.roleAssignmentId = $id.Replace('77777777-7777-4777-8777-777777777777', $binding.subscriptionId)
    $azure.Expected.principalId = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
    { Start-MaesterOwnedOperation @azure } | Should -Throw '*outside its explicit scope*'
  }

  It 'requires an exact owned parent before accepting parent-covered mutations' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $parent = Start-MaesterOwnedOperation -Session $session -Key 'app' -Kind EntraApplication -PlanHash ('a' * 64) -Ownership Created -Expected @{ purpose = 'EasyAuth'; displayName = 'test' }
    $mutation = @{ Session = $session; Key = 'app-config'; Kind = 'ApplicationConfiguration'; Ownership = 'Mutation'; PlanHash = 'b' * 64; Expected = @{ applicationObjectId = $expected.principalId; appId = $expected.resourceId }; CoveredByOperationId = $parent.operationId }
    { Start-MaesterOwnedOperation @mutation } | Should -Throw '*applied owned creation*'
    Complete-MaesterOwnedOperation -Session $session -OperationId $parent.operationId -ExactIds @{ applicationObjectId = $expected.principalId; appId = $expected.resourceId } | Out-Null
    $child = Start-MaesterOwnedOperation @mutation
    { Set-MaesterOwnedOperationState -Session $session -OperationId $parent.operationId -State deleting } | Should -Throw '*unresolved covered mutation*'
    Complete-MaesterOwnedOperation -Session $session -OperationId $child.operationId -ExactIds @{ applicationObjectId = $expected.principalId } | Out-Null
    (Get-MaesterOwnershipJournal $session).records[1].coveredByOperationId | Should -BeExactly $parent.operationId
    Set-MaesterOwnedOperationState -Session $session -OperationId $parent.operationId -State conflict | Out-Null
    (Get-MaesterOwnershipJournal $session).records[0].state | Should -BeExactly 'conflict'
    (Get-MaesterOwnershipJournal $session).records[1].coveredByOperationId | Should -BeExactly $parent.operationId
  }

  It 'binds ADO authorization aliases to the exact owned <ResourceType> parent' -ForEach @(
    @{ ResourceType = 'repository'; ParentKind = 'AdoRepository'; IdName = 'repositoryId'; Composite = $true }
    @{ ResourceType = 'endpoint'; ParentKind = 'AdoServiceConnection'; IdName = 'serviceConnectionId'; Composite = $false }
  ) {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $parentExpected = @{ organizationId = $expected.principalId; projectId = $expected.resourceId }
    $parent = Start-MaesterOwnedOperation -Session $session -Key 'parent' -Kind $ParentKind -PlanHash ('b' * 64) -Ownership Created -Expected $parentExpected
    $parentIds = @{}; $parentIds[$IdName] = $expected.appRoleId
    Complete-MaesterOwnedOperation -Session $session -OperationId $parent.operationId -ExactIds $parentIds | Out-Null
    $resourceId = if ($Composite) { "$($expected.resourceId).$($expected.appRoleId)" } else { $expected.appRoleId }
    $childExpected = @{ organizationId = $expected.principalId; projectId = $expected.resourceId; resourceType = $ResourceType; resourceId = $resourceId }
    $child = Start-MaesterOwnedOperation -Session $session -Key 'authorization' -Kind AdoPipelineAuthorization -PlanHash ('b' * 64) -Ownership Mutation -Expected $childExpected -CoveredByOperationId $parent.operationId -Before @{allPipelinesAuthorized=$false} -After @{allPipelinesAuthorized=$true}
    Complete-MaesterOwnedOperation -Session $session -OperationId $child.operationId -ExactIds @{resourceId=$resourceId} | Out-Null
    (Get-MaesterOwnershipJournal $session).records[1].coveredByOperationId | Should -BeExactly $parent.operationId
  }

  It 'rejects an ADO alias that names another project despite a matching parent GUID' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $parent = Start-MaesterOwnedOperation -Session $session -Key 'parent' -Kind AdoRepository -PlanHash ('b' * 64) -Ownership Created -Expected @{organizationId=$expected.principalId;projectId=$expected.resourceId}
    Complete-MaesterOwnedOperation -Session $session -OperationId $parent.operationId -ExactIds @{repositoryId=$expected.appRoleId} | Out-Null
    { Start-MaesterOwnedOperation -Session $session -Key 'authorization' -Kind AdoPipelineAuthorization -PlanHash ('b' * 64) -Ownership Mutation -Expected @{organizationId=$expected.principalId;projectId='77777777-7777-4777-8777-777777777777';resourceType='repository';resourceId="77777777-7777-4777-8777-777777777777.$($expected.appRoleId)"} -CoveredByOperationId $parent.operationId -Before @{allPipelinesAuthorized=$false} -After @{allPipelinesAuthorized=$true} } | Should -Throw '*exact owned parent*'
    (Get-MaesterOwnershipJournal $session).records.Count | Should -Be 1
  }

  It 'does not accept a matching appId as coverage for a different application object' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $parent = Start-MaesterOwnedOperation -Session $session -Key 'app' -Kind EntraApplication -PlanHash ('b' * 64) -Ownership Created -Expected @{purpose='EasyAuth';displayName='owned'}
    Complete-MaesterOwnedOperation -Session $session -OperationId $parent.operationId -ExactIds @{applicationObjectId=$expected.principalId;appId=$expected.resourceId} | Out-Null
    { Start-MaesterOwnedOperation -Session $session -Key 'wrong-app' -Kind ApplicationConfiguration -Ownership Mutation -PlanHash ('b' * 64) -Expected @{applicationObjectId=$expected.appRoleId;appId=$expected.resourceId} -CoveredByOperationId $parent.operationId } | Should -Throw '*exact owned parent*'
    (Get-MaesterOwnershipJournal $session).records.Count | Should -Be 1
  }

  It 'retains only sanitized creation configuration for exact owned applications' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $configuration = @{redirectUris=@('https://owned.azurewebsites.net/.auth/login/aad/callback');identifierUris=@();groupMembershipClaims='SecurityGroup';enableIdTokenIssuance=$true;enableAccessTokenIssuance=$false;signInAudience='AzureADMyOrg'}
    $operation = Start-MaesterOwnedOperation -Session $session -Key 'configured-app' -Kind EntraApplication -PlanHash ('b' * 64) -Ownership Created -Expected @{purpose='EasyAuth';displayName='owned'} -After $configuration
    Complete-MaesterOwnedOperation -Session $session -OperationId $operation.operationId -ExactIds @{applicationObjectId=$expected.principalId;appId=$expected.resourceId} | Out-Null
    $record = (Get-MaesterOwnershipJournal $session).records[0]
    $record.after.signInAudience | Should -BeExactly 'AzureADMyOrg'
    $record.after.redirectUris | Should -BeExactly $configuration.redirectUris
    $configuration.passwordCredentials = @('never-persist')
    { Start-MaesterOwnedOperation -Session $session -Key 'unsafe-app' -Kind EntraApplication -PlanHash ('b' * 64) -Ownership Created -Expected @{purpose='Runtime';displayName='unsafe'} -After $configuration } | Should -Throw '*unsupported field*'
    $configuration.Remove('passwordCredentials')
    $configuration.signInAudience = 'Unrecognized'
    { Start-MaesterOwnedOperation -Session $session -Key 'invalid-audience' -Kind EntraApplication -PlanHash ('b' * 64) -Ownership Created -Expected @{purpose='Runtime';displayName='unsafe'} -After $configuration } | Should -Throw '*enum*'
  }

  It 'allows additive pipeline revision readback but never replacement of acknowledged IDs' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $operation = Start-MaesterOwnedOperation -Session $session -Key 'pipeline' -Kind AdoPipeline -PlanHash ('d' * 64) -Ownership Created -Expected @{ organizationId = $expected.principalId; projectId = $expected.resourceId; repositoryId = $expected.appRoleId; yamlPath = '/.pipelines/maester.yml'; branch = 'refs/heads/main' }
    Complete-MaesterOwnedOperation -Session $session -OperationId $operation.operationId -ExactIds @{ pipelineId = '12' } | Out-Null
    Complete-MaesterOwnedOperation -Session $session -OperationId $operation.operationId -ExactIds @{ pipelineId = '12'; pipelineRevision = '2' } | Out-Null
    { Complete-MaesterOwnedOperation -Session $session -OperationId $operation.operationId -ExactIds @{ pipelineId = '13'; pipelineRevision = '2' } } | Should -Throw '*cannot be replaced*'
    { Complete-MaesterOwnedOperation -Session $session -OperationId $operation.operationId -ExactIds @{ pipelineId = '12' } } | Should -Throw '*cannot be replaced*'
    (Get-MaesterOwnershipJournal $session).records[0].exactIds.pipelineRevision | Should -BeExactly '2'
  }

  It 'requires an owned deleting pipeline and durably seals the original acknowledgement' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $graph = Start-MaesterOwnedOperation -Session $session @parameters
    $null = Complete-MaesterOwnedOperation -Session $session -OperationId $graph.operationId -ExactIds @{ assignmentId = 'unrelated-role' }
    $null = Set-MaesterOwnedOperationState -Session $session -OperationId $graph.operationId -State deleting
    { Set-MaesterOwnedOperationState -Session $session -OperationId $graph.operationId -State deleting -DeleteStatusCode 204 } |
      Should -Throw '*existing deleting receipt*'

    $pipelineTarget = @{
      organizationId = $expected.principalId; projectId = $expected.resourceId; repositoryId = $expected.appRoleId
      yamlPath = '/pipelines/maester.yml'; branch = 'refs/heads/main'
    }
    $pipeline = Start-MaesterOwnedOperation -Session $session -Key 'pipeline-delete' -Kind AdoPipeline -PlanHash ('d' * 64) -Ownership Created -Expected $pipelineTarget
    $null = Complete-MaesterOwnedOperation -Session $session -OperationId $pipeline.operationId -ExactIds @{ pipelineId = '42'; pipelineRevision = '3' }
    $state = @{ Session = $session; OperationId = $pipeline.operationId }
    { Set-MaesterOwnedOperationState @state -State deleting -DeleteStatusCode 204 } | Should -Throw '*existing deleting receipt*'
    $null = Set-MaesterOwnedOperationState @state -State deleting
    { Set-MaesterOwnedOperationState @state -State deleted } | Should -Throw '*without durable DELETE acknowledgement*'
    { Set-MaesterOwnedOperationState @state -State deleting -DeleteStatusCode 404 } | Should -Throw
    $ack = Set-MaesterOwnedOperationState @state -State deleting -DeleteStatusCode 204
    (Set-MaesterOwnedOperationState @state -State deleting -DeleteStatusCode 204).updatedUtc | Should -BeExactly $ack.updatedUtc
    { Set-MaesterOwnedOperationState @state -State deleting -DeleteStatusCode 200 } | Should -Throw '*cannot be replaced*'

    $session.Dispose()
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding -RequireExisting
    $state.Session = $session
    $completed = Set-MaesterOwnedOperationState @state -State deleted
    $completed.deleteStatusCode | Should -Be 204
    $completed.exactIds.pipelineId | Should -BeExactly '42'
    $completed.exactIds.pipelineRevision | Should -BeExactly '3'
  }

  It 'retains optional immutable runtime and ADO anchors on reopen' {
    $binding.runtimeResourceId = "$($binding.resourceGroupId)/providers/Microsoft.Automation/automationAccounts/runtime"
    $binding.runtimePrincipalId = $expected.principalId
    $binding.adoOrganizationUrl = 'https://dev.azure.com/example'
    $binding.organizationId = $expected.resourceId
    $binding.projectId = $expected.appRoleId
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $session.Dispose()
    $binding.runtimePrincipalId = '77777777-7777-4777-8777-777777777777'
    { Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding } | Should -Throw '*binding*'
  }

  It 'accepts composite ADO repository permission IDs and rejects a different project' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $composite = "$($expected.resourceId).$($expected.appRoleId)"
    $operation = Start-MaesterOwnedOperation -Session $session -Key 'repository-auth' -Kind AdoPipelineAuthorization -Ownership Mutation -PlanHash ('e' * 64) -Expected @{ organizationId = $expected.principalId; projectId = $expected.resourceId; resourceType = 'repository'; resourceId = $composite } -Before @{ allPipelinesAuthorized = $false } -After @{ allPipelinesAuthorized = $true }
    Complete-MaesterOwnedOperation -Session $session -OperationId $operation.operationId -ExactIds @{ resourceId = $composite } | Out-Null
    { Start-MaesterOwnedOperation -Session $session -Key 'wrong-project' -Kind AdoPipelineAuthorization -Ownership Mutation -PlanHash ('e' * 64) -Expected @{ organizationId = $expected.principalId; projectId = $expected.appRoleId; resourceType = 'repository'; resourceId = $composite } -Before @{ allPipelinesAuthorized = $false } -After @{ allPipelinesAuthorized = $true } } | Should -Throw '*exact project*'
  }

  Context 'Complete Azure DevOps mutation inventories' {
    BeforeEach {
      $binding.adoOrganizationUrl = 'https://dev.azure.com/example'
      $binding.organizationId = $expected.principalId
      $binding.adoProjectId = $expected.resourceId
      $endpoint = $expected.appRoleId
      $permission = @{
        Key = 'endpoint-access'
        Kind = 'AdoPipelineAuthorization'
        PlanHash = 'e' * 64
        Ownership = 'Mutation'
        Expected = @{
          organizationId = $binding.organizationId; projectId = $binding.adoProjectId
          resourceType = 'endpoint'; resourceId = $endpoint; pipelineId = '23'
        }
        Before = @{ allPipelinesAuthorized = $false; pipelinePermissions = @(@{ pipelineId = '19'; authorized = $false }) }
        After = @{
          allPipelinesAuthorized = $false
          pipelinePermissions = @(@{ pipelineId = '19'; authorized = $false }, @{ pipelineId = '23'; authorized = $true })
          pipelineIds = @('23')
        }
      }
      $references = @(
        @{ projectId = $binding.adoProjectId; projectNameSha256 = '1' * 64; nameSha256 = '2' * 64; descriptionSha256 = $null }
        @{ projectId = '77777777-7777-4777-8777-777777777777'; projectNameSha256 = '3' * 64; nameSha256 = '4' * 64; descriptionSha256 = '5' * 64 }
      )
      $endpointBinding = @{
        Key = 'endpoint-binding'
        Kind = 'AdoServiceConnectionBinding'
        PlanHash = 'f' * 64
        Ownership = 'Mutation'
        Expected = @{
          organizationId = $binding.organizationId; projectId = $binding.adoProjectId
          serviceConnectionId = $endpoint; applicationObjectId = '88888888-8888-4888-8888-888888888888'
          appId = '99999999-9999-4999-8999-999999999999'
        }
        Before = @{
          projectReferences = $references; isShared = $true; isDraft = $false; isReady = $true
          appId = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'; scope = $binding.resourceGroupId
          issuer = 'https://issuer.example'; subject = 'previous-subject'
        }
      }
      $endpointBinding.After = $endpointBinding.Before.Clone()
      $endpointBinding.After.appId = $endpointBinding.Expected.appId
      $endpointBinding.After.subject = 'new-subject'
    }

    It 'persists both inventories and acknowledges a reordered readback of the same identities' {
      $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
      $operation = Start-MaesterOwnedOperation -Session $session @endpointBinding
      $observed = $endpointBinding.After.Clone()
      $observed.projectReferences = @($references[0])
      $endpointAck = @{ Session = $session; OperationId = $operation.operationId; ExactIds = @{ serviceConnectionId = $endpoint } }
      { Complete-MaesterOwnedOperation @endpointAck -After $observed } | Should -Throw '*differs from the planned*'
      $observed.projectReferences = @($references[1], $references[0])
      $observed.subject = "new-$([char]0x00ad)subject"
      { Complete-MaesterOwnedOperation @endpointAck -After $observed } | Should -Throw '*differs from the planned*'
      $observed.subject = $endpointBinding.After.subject
      $null = Complete-MaesterOwnedOperation @endpointAck -After $observed
      $operation = Start-MaesterOwnedOperation -Session $session @permission
      $observed = $permission.After.Clone()
      $observed.pipelinePermissions = @($permission.After.pipelinePermissions[1], $permission.After.pipelinePermissions[0])
      $ack = @{ Session = $session; OperationId = $operation.operationId; ExactIds = @{ resourceId = $endpoint }; After = $observed }
      $first = Complete-MaesterOwnedOperation @ack
      (Complete-MaesterOwnedOperation @ack).updatedUtc | Should -BeExactly $first.updatedUtc
      $session.Dispose()
      $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding -RequireExisting
      $records = (Get-MaesterOwnershipJournal $session).records
      $records[0].after.projectReferences.Count | Should -Be 2
      $records[0].after.projectReferences[0].descriptionSha256 | Should -BeNullOrEmpty
      $records[0].after.projectReferences[1].descriptionSha256 | Should -BeExactly ('5' * 64)
      $records[1].before.pipelinePermissions[0].authorized | Should -BeFalse
      $records[1].after.pipelinePermissions[1].pipelineId | Should -BeExactly '23'
      $records[1].after.pipelinePermissions[1].authorized | Should -BeTrue
    }

    It 'preserves explicit empty permissions, and existing records without full inventories' {
      $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
      $permission.Before.pipelinePermissions = @()
      $operation = Start-MaesterOwnedOperation -Session $session @permission
      $operation.before.pipelinePermissions.Count | Should -Be 0
      $null = Complete-MaesterOwnedOperation -Session $session -OperationId $operation.operationId -ExactIds @{ resourceId = $endpoint } -After $permission.After
      foreach ($snapshot in @($endpointBinding.Before, $endpointBinding.After)) {
        $snapshot.Remove('projectReferences')
        $snapshot.Remove('isShared')
      }
      $operation = Start-MaesterOwnedOperation -Session $session @endpointBinding
      Complete-MaesterOwnedOperation -Session $session -OperationId $operation.operationId -ExactIds @{ serviceConnectionId = $endpoint } | Out-Null
      (Get-MaesterOwnershipJournal $session).records[1].after.Contains('projectReferences') | Should -BeFalse
    }

    It 'rejects a permission inventory with <Case> before recording a pending operation' -TestCases @(
      @{ Case = 'a missing paired snapshot'; ErrorPattern = '*paired*' }
      @{ Case = 'a null array'; ErrorPattern = '*bounded*' }
      @{ Case = 'a non-Boolean authorization'; ErrorPattern = '*Boolean pipeline permission*' }
      @{ Case = 'a missing all-pipelines field'; ErrorPattern = '*all-pipelines authorization*' }
      @{ Case = 'a duplicate identity'; ErrorPattern = '*duplicate identity*' }
      @{ Case = 'a legacy ID mismatch'; ErrorPattern = '*disagree*' }
      @{ Case = 'no organization URL'; ErrorPattern = '*immutable organization URL*' }
      @{ Case = 'a foreign project'; ErrorPattern = '*immutable binding*' }
    ) {
      param($Case, $ErrorPattern)
      switch ($Case) {
        'a missing paired snapshot' { $permission.Before.Remove('pipelinePermissions') }
        'a null array' { $permission.Before.pipelinePermissions = $null }
        'a non-Boolean authorization' { $permission.Before.pipelinePermissions[0].authorized = 'false' }
        'a missing all-pipelines field' { $permission.Before.Remove('allPipelinesAuthorized') }
        'a duplicate identity' { $permission.After.pipelinePermissions += @{ pipelineId = '19'; authorized = $true } }
        'a legacy ID mismatch' { $permission.After.pipelineIds = @('19') }
        'no organization URL' { $binding.Remove('adoOrganizationUrl') }
        'a foreign project' { $permission.Expected.projectId = $endpoint }
      }
      $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
      { Start-MaesterOwnedOperation -Session $session @permission } | Should -Throw $ErrorPattern
      (Get-MaesterOwnershipJournal $session).records.Count | Should -Be 0
    }

    It 'rejects an endpoint inventory with <Case> before recording a pending operation' -TestCases @(
      @{ Case = 'a missing target reference'; ErrorPattern = '*exact target project reference*' }
      @{ Case = 'raw provider text'; ErrorPattern = '*SHA256 digest*' }
      @{ Case = 'a provider payload'; ErrorPattern = '*unsupported field*' }
      @{ Case = 'a duplicate project'; ErrorPattern = '*duplicate identity*' }
      @{ Case = 'a missing provider status'; ErrorPattern = '*missing*isReady*' }
      @{ Case = 'a foreign application in the after snapshot'; ErrorPattern = '*exact expected application ID*' }
    ) {
      param($Case, $ErrorPattern)
      switch ($Case) {
        'a missing target reference' { $endpointBinding.Before.projectReferences = @($references[1]) }
        'raw provider text' { $references[1].descriptionSha256 = 'private description' }
        'a provider payload' { $references[1].authorization = @{ unsafe = 'example' } }
        'a duplicate project' { $endpointBinding.Before.projectReferences += $references[0] }
        'a missing provider status' { $endpointBinding.Before.Remove('isReady') }
        'a foreign application in the after snapshot' { $endpointBinding.After.appId = $endpointBinding.Before.appId }
      }
      $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
      { Start-MaesterOwnedOperation -Session $session @endpointBinding } | Should -Throw $ErrorPattern
      (Get-MaesterOwnershipJournal $session).records.Count | Should -Be 0
    }

    It 'keeps the pending snapshot after absent, partial, or drifted observations' {
      $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
      $operation = Start-MaesterOwnedOperation -Session $session @permission
      $ack = @{ Session = $session; OperationId = $operation.operationId; ExactIds = @{ resourceId = $endpoint } }
      $digest = (Get-FileHash -LiteralPath $path).Hash
      { Complete-MaesterOwnedOperation @ack } | Should -Throw '*explicit observed after values*'
      $observed = $permission.After.Clone()
      $observed.pipelinePermissions = @($permission.After.pipelinePermissions[1])
      { Complete-MaesterOwnedOperation @ack -After $observed } | Should -Throw '*differs from the planned*'
      $observed = $permission.After.Clone()
      $observed.allPipelinesAuthorized = $true
      { Complete-MaesterOwnedOperation @ack -After $observed } | Should -Throw '*differs from the planned*'
      { Complete-MaesterOwnedOperation @ack -After $permission.After -ErrorAction Stop } | Should -Not -Throw
      $appliedDigest = (Get-FileHash -LiteralPath $path).Hash
      $appliedDigest | Should -Not -Be $digest
      { Complete-MaesterOwnedOperation @ack -After $observed } | Should -Throw '*differs from the planned*'
      (Get-FileHash -LiteralPath $path).Hash | Should -Be $appliedDigest
    }
  }

  It 'accepts safe opaque Exchange identities without storing provider result blobs' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $operation = Start-MaesterOwnedOperation -Session $session -Key 'exchange-role' -Kind ExchangeRoleAssignment -Ownership Created -PlanHash ('f' * 64) -Expected @{ servicePrincipalId = $expected.principalId; roleName = 'View-Only Configuration' }
    Complete-MaesterOwnedOperation -Session $session -OperationId $operation.operationId -ExactIds @{ exchangeRoleAssignmentId = 'Example Organization\Maester View-Only' } | Out-Null
    (Get-MaesterOwnershipJournal $session).records[0].exactIds.exchangeRoleAssignmentId | Should -BeExactly 'Example Organization\Maester View-Only'
  }

  It 'enforces the lifecycle lock in another PowerShell process' {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $scriptPath = Join-Path $root 'lock-check.ps1'
    $bindingPath = Join-Path $root 'binding.json'
    $binding | ConvertTo-Json | Set-Content $bindingPath
    @'
param($ModulePath, $Root, $BindingPath)
Import-Module $ModulePath -Force
$binding = Get-Content $BindingPath -Raw | ConvertFrom-Json -AsHashtable
try { $session = Open-MaesterOwnershipJournal -ProjectRoot $Root -Binding $binding -LockTimeoutMilliseconds 50; $session.Dispose(); exit 10 }
catch { if ($_.Exception.Message -notlike '*lifecycle lock*') { exit 11 }; exit 0 }
'@ | Set-Content $scriptPath
    $info = [Diagnostics.ProcessStartInfo]::new((Join-Path $PSHOME 'pwsh'))
    $info.UseShellExecute = $false
    foreach ($argument in @('-NoProfile', '-File', $scriptPath, $modulePath, $root, $bindingPath)) { $info.ArgumentList.Add($argument) }
    $process = [Diagnostics.Process]::Start($info)
    try {
      $process.WaitForExit(10000) | Should -BeTrue
      $process.ExitCode | Should -Be 0
    } finally { if (-not $process.HasExited) { $process.Kill() }; $process.Dispose() }
  }
}


Describe 'Bounded owned repository publication successors' {
  BeforeEach {
    $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
    [IO.Directory]::CreateDirectory($root) | Out-Null
    $binding = @{environmentName='publication-test';solutionName='maester';tenantId='11111111-1111-4111-8111-111111111111';subscriptionId='22222222-2222-4222-8222-222222222222';setupClientId='33333333-3333-4333-8333-333333333333';resourceGroupId='/subscriptions/22222222-2222-4222-8222-222222222222/resourceGroups/publication-test'}
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
    $path = Join-Path $root '.azure/publication-test/maester-setup-ownership.json'
    $repositoryId = '66666666-6666-4666-8666-666666666666'
    $target = @{organizationId='44444444-4444-4444-8444-444444444444';projectId='55555555-5555-4555-8555-555555555555';repositoryId=$repositoryId;branch='refs/heads/main'}
    $parent = Start-MaesterOwnedOperation -Session $session -Key 'repo' -Kind AdoRepository -Ownership Created -PlanHash ('a'*64) -Expected @{organizationId=$target.organizationId;projectId=$target.projectId}
    Complete-MaesterOwnedOperation -Session $session -OperationId $parent.operationId -ExactIds @{repositoryId=$repositoryId} | Out-Null
    $publicationParameters = @{Session=$session;Key='publication:initial';Kind='AdoRepositoryPublication';Ownership='Mutation';PlanHash=('b'*64);Expected=$target;Before=@{commitId=('0'*40)};After=@{commitId=('a'*40);files=@(@{path='azure-pipelines.yml';blobId=('d'*40)})};CoveredByOperationId=$parent.operationId}
    $first = Start-MaesterOwnedOperation @publicationParameters
    Complete-MaesterOwnedOperation -Session $session -OperationId $first.operationId -ExactIds @{repositoryId=$repositoryId;commitId=('a'*40)} | Out-Null
    $firstSnapshot = (Get-MaesterOwnershipJournal $session).records[1] | ConvertTo-Json -Depth 16 -Compress
    $successor = @{Session=$session;Key='publication:next';Kind='AdoRepositoryPublication';Ownership='Mutation';PlanHash=('c'*64);Expected=$target;Before=@{commitId=('a'*40)};After=@{commitId=('b'*40);files=@(@{path='azure-pipelines.yml';blobId=('e'*40)})};CoveredByOperationId=$parent.operationId;SupersedesOperationId=$first.operationId}
  }
  AfterEach { if ($null -ne $session) { $session.Dispose() } }
  It 'durably appends pending intent and completes a linear update without changing its predecessor' {
    $next = Start-MaesterOwnedOperation @successor
    $journal = Get-MaesterOwnershipJournal $session
    $journal.records.Count | Should -Be 3
    $journal.records[2].state | Should -BeExactly pending
    $journal.records[2].exactIds.Count | Should -Be 0
    $journal.records[2].supersedesOperationId | Should -BeExactly $first.operationId
    ($journal.records[1] | ConvertTo-Json -Depth 16 -Compress) | Should -BeExactly $firstSnapshot
    Complete-MaesterOwnedOperation -Session $session -OperationId $next.operationId -ExactIds @{repositoryId=$repositoryId;commitId=('b'*40)} | Out-Null
    $session.Dispose()
    $session = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding -RequireExisting
    $journal = Get-MaesterOwnershipJournal $session
    $journal.records[2].after.commitId | Should -BeExactly ('b'*40)
    ($journal.records[1] | ConvertTo-Json -Depth 16 -Compress) | Should -BeExactly $firstSnapshot
    $unchanged = [IO.File]::ReadAllText($path)
    Complete-MaesterOwnedOperation -Session $session -OperationId $next.operationId -ExactIds @{repositoryId=$repositoryId;commitId=('b'*40)} | Out-Null
    [IO.File]::ReadAllText($path) | Should -BeExactly $unchanged
  }

  It 'still rejects duplicate targets without an explicit successor and unchanged publications with one' {
    $successor.Remove('SupersedesOperationId')
    { Start-MaesterOwnedOperation @successor } | Should -Throw '*same active ownership target tuple*'
    $successor.SupersedesOperationId = $first.operationId
    $successor.After.commitId = 'a'*40
    { Start-MaesterOwnedOperation @successor } | Should -Throw '*no-op*preserve*'
    (Get-MaesterOwnershipJournal $session).records.Count | Should -Be 2
  }

  It 'requires the exact commit boundary and same <Field>' -ForEach @(
    @{Field='organizationId';Value='77777777-7777-4777-8777-777777777777'},
    @{Field='projectId';Value='77777777-7777-4777-8777-777777777777'},
    @{Field='repositoryId';Value='77777777-7777-4777-8777-777777777777'},
    @{Field='branch';Value='refs/heads/other'}
  ) {
    $successor.Expected[$Field] = $Value
    { Start-MaesterOwnedOperation @successor } | Should -Throw '*same exact owned parent and target*'
    (Get-MaesterOwnershipJournal $session).records.Count | Should -Be 2
  }

  It 'rejects a stale before commit and preserves original applied evidence' {
    $successor.Before.commitId = 'f'*40
    { Start-MaesterOwnedOperation @successor } | Should -Throw '*before commit*predecessor after commit*'
    (Get-MaesterOwnershipJournal $session).records.Count | Should -Be 2
    ((Get-MaesterOwnershipJournal $session).records[1] | ConvertTo-Json -Depth 16 -Compress) | Should -BeExactly $firstSnapshot
  }

  It 'forbids cross-parent and shared/adopted publication successors' {
    $successor.Remove('CoveredByOperationId')
    { Start-MaesterOwnedOperation @successor } | Should -Throw '*Only an owned-parent*'
    $otherParent = Start-MaesterOwnedOperation -Session $session -Key 'other-repo' -Kind AdoRepository -Ownership Created -PlanHash ('a'*64) -Expected @{organizationId=$target.organizationId;projectId='88888888-8888-4888-8888-888888888888';repositoryName='other'}
    Complete-MaesterOwnedOperation -Session $session -OperationId $otherParent.operationId -ExactIds @{repositoryId='77777777-7777-4777-8777-777777777777'} | Out-Null
    $successor.CoveredByOperationId = $otherParent.operationId
    { Start-MaesterOwnedOperation @successor } | Should -Throw '*same exact owned parent and target*'
  }

  It 'blocks retries and branching while a successor outcome is unknown or already applied' {
    $next = Start-MaesterOwnedOperation @successor
    { Start-MaesterOwnedOperation @successor } | Should -Throw '*do not repeat*'
    $successor.Key = 'publication:fork'
    { Start-MaesterOwnedOperation @successor } | Should -Throw '*branching chains*'
    { Set-MaesterOwnedOperationState -Session $session -OperationId $parent.operationId -State deleting } | Should -Throw '*unresolved covered mutation*'
    Complete-MaesterOwnedOperation -Session $session -OperationId $next.operationId -ExactIds @{repositoryId=$repositoryId;commitId=('b'*40)} | Out-Null
    { Start-MaesterOwnedOperation @successor } | Should -Throw '*branching chains*'
    $successor.SupersedesOperationId = $next.operationId
    $successor.Before.commitId = 'b'*40
    $successor.After.commitId = 'c'*40
    $third = Start-MaesterOwnedOperation @successor
    Set-MaesterOwnedOperationState -Session $session -OperationId $third.operationId -State conflict | Out-Null
    { Set-MaesterOwnedOperationState -Session $session -OperationId $parent.operationId -State deleting } | Should -Throw '*unresolved covered mutation*'
    $successor.Key = 'publication:conflict-retry'
    $successor.SupersedesOperationId = $third.operationId
    { Start-MaesterOwnedOperation @successor } | Should -Throw '*current applied receipt*'
  }

  It 'does not change the planned commit while acknowledging a response' {
    $next = Start-MaesterOwnedOperation @successor
    { Complete-MaesterOwnedOperation -Session $session -OperationId $next.operationId -ExactIds @{repositoryId=$repositoryId;commitId=('f'*40)} } | Should -Throw '*response commit differs*'
    { Complete-MaesterOwnedOperation -Session $session -OperationId $next.operationId -ExactIds @{repositoryId=$repositoryId;commitId=('f'*40)} -After @{commitId=('f'*40)} } | Should -Throw '*cannot replace its planned after commit*'
    { Complete-MaesterOwnedOperation -Session $session -OperationId $next.operationId -ExactIds @{repositoryId=$repositoryId} } | Should -Throw '*exact acknowledged commit*'
    (Get-MaesterOwnershipJournal $session).records[2].state | Should -BeExactly pending
  }

  It 'does not permit the remote update when the pending successor checkpoint fails' {
    $before = [IO.File]::ReadAllText($path)
    Mock -ModuleName Maester-OwnershipJournal Move-MaesterJournalCheckpoint { throw 'injected pending successor failure' }
    $remoteCalled = $false
    { Start-MaesterOwnedOperation @successor; $remoteCalled = $true } | Should -Throw '*injected pending successor*'
    $remoteCalled | Should -BeFalse
    [IO.File]::ReadAllText($path) | Should -BeExactly $before
  }

  It 'never enriches an applied legacy publication receipt in place' {
    $publicationParameters.Key = 'publication:legacy'
    $publicationParameters.Expected.branch = 'refs/heads/legacy'
    $legacy = Start-MaesterOwnedOperation @publicationParameters
    Complete-MaesterOwnedOperation -Session $session -OperationId $legacy.operationId -ExactIds @{repositoryId=$repositoryId} | Out-Null
    $before = [IO.File]::ReadAllText($path)
    { Complete-MaesterOwnedOperation -Session $session -OperationId $legacy.operationId -ExactIds @{repositoryId=$repositoryId;commitId=('a'*40)} } | Should -Throw '*cannot be replaced or enriched*'
    [IO.File]::ReadAllText($path) | Should -BeExactly $before
  }

  It 'does not turn an adopted publication receipt into an owned successor chain' {
    $publicationParameters.Key = 'publication:adopted'
    $publicationParameters.Expected.branch = 'refs/heads/adopted'
    $publicationParameters.Remove('CoveredByOperationId')
    $adopted = Start-MaesterOwnedOperation @publicationParameters
    Complete-MaesterOwnedOperation -Session $session -OperationId $adopted.operationId -ExactIds @{repositoryId=$repositoryId;commitId=('a'*40)} | Out-Null
    $successor.SupersedesOperationId = $adopted.operationId
    { Start-MaesterOwnedOperation @successor } | Should -Throw '*same exact owned parent and target*'
  }

  It 'retains pending update intent if response checkpoint fails' {
    $next = Start-MaesterOwnedOperation @successor
    $before = [IO.File]::ReadAllText($path)
    Mock -ModuleName Maester-OwnershipJournal Move-MaesterJournalCheckpoint { throw 'injected successor checkpoint failure' }
    { Complete-MaesterOwnedOperation -Session $session -OperationId $next.operationId -ExactIds @{repositoryId=$repositoryId;commitId=('b'*40)} } | Should -Throw '*injected successor*'
    [IO.File]::ReadAllText($path) | Should -BeExactly $before
    (Get-MaesterOwnershipJournal $session).records[2].state | Should -BeExactly pending
  }

  It 'rejects forged <Tampering> chains when reopening' -ForEach @(@{Tampering='missing'},@{Tampering='cycle'},@{Tampering='branching'},@{Tampering='boundary'},@{Tampering='unlinked'}) {
    $next = Start-MaesterOwnedOperation @successor
    Complete-MaesterOwnedOperation -Session $session -OperationId $next.operationId -ExactIds @{repositoryId=$repositoryId;commitId=('b'*40)} | Out-Null
    $journal = Get-MaesterOwnershipJournal $session
    switch ($Tampering) {
      missing { $journal.records[2].supersedesOperationId = '77777777-7777-4777-8777-777777777777' }
      cycle { $journal.records[1].supersedesOperationId = $next.operationId }
      branching {
        $fork = $journal.records[2] | ConvertTo-Json -Depth 16 | ConvertFrom-Json -AsHashtable -DateKind String
        $fork.operationId = '77777777-7777-4777-8777-777777777777'; $fork.key = 'publication:forged-fork'
        $journal.records = @($journal.records) + @($fork)
      }
      boundary { $journal.records[2].before.commitId = 'f'*40 }
      unlinked { $journal.records[2].Remove('supersedesOperationId') }
    }
    $journal | ConvertTo-Json -Depth 16 -Compress | Set-Content -LiteralPath $path
    { Get-MaesterOwnershipJournal $session } | Should -Throw
  }

  It 'keeps retained chain links valid through normal owned-parent cleanup transitions' {
    $next = Start-MaesterOwnedOperation @successor
    Complete-MaesterOwnedOperation -Session $session -OperationId $next.operationId -ExactIds @{repositoryId=$repositoryId;commitId=('b'*40)} | Out-Null
    foreach ($record in @($parent, $first, $next)) {
      Set-MaesterOwnedOperationState -Session $session -OperationId $record.operationId -State deleting | Out-Null
      Set-MaesterOwnedOperationState -Session $session -OperationId $record.operationId -State deleted | Out-Null
    }
    $journal = Get-MaesterOwnershipJournal $session
    @($journal.records | Where-Object state -CEQ deleted).Count | Should -Be 3
    $journal.records[2].supersedesOperationId | Should -BeExactly $first.operationId
    $journal.records[1].after.commitId | Should -BeExactly ('a'*40)
  }
}
