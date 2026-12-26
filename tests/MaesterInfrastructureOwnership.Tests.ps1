BeforeAll {
  $repoRoot = Split-Path $PSScriptRoot -Parent
  Import-Module (Join-Path $repoRoot 'components/powershell/maester-azd-hooks/Maester-InfrastructureOwnership.psm1') -Force
}

AfterAll { Remove-Module Maester-InfrastructureOwnership -Force -ErrorAction SilentlyContinue }

Describe 'Fresh dedicated resource-group ownership' {
  BeforeEach {
    $script:root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
    New-Item (Join-Path $root 'infra') -ItemType Directory -Force | Out-Null
    Set-Content (Join-Path $root 'infra/main.bicep') 'targetScope = ''resourceGroup'''
    $script:parameters = @{ ProjectRoot = $root; EnvironmentName = 'fresh'; SolutionName = 'function-app';
      SubscriptionId = '11111111-1111-4111-8111-111111111111'; TenantId = '22222222-2222-4222-8222-222222222222' }
    $script:groupId = "/subscriptions/$($parameters.SubscriptionId)/resourceGroups/rg-fresh"
    $script:resourceId = "$groupId/providers/Microsoft.Storage/storageAccounts/stfresh"
    $script:lockId = "$resourceId/providers/Microsoft.Authorization/locks/lock-cannot-delete-storage"
    $script:receiptPath = Join-Path $root '.azure/fresh/maester-infrastructure-ownership.json'
    $global:InfrastructureTestState = @{
      Values = @{ AZURE_ENV_NAME = 'fresh'; AZURE_SUBSCRIPTION_ID = $parameters.SubscriptionId; AZURE_TENANT_ID = $parameters.TenantId;
        AZURE_LOCATION = 'eastus2'; AZURE_RESOURCE_GROUP = 'rg-fresh' }
      GroupId = $groupId; Group = @{ error = @{ code = 'ResourceGroupNotFound' } }; GetStatus = 404; CreateStatus = 201; CreateThrow = $false; CreateCanceled = $false; WrongId = $false; ArrayCreateId = $false
      ResourceIds = @($resourceId); LockIds = @(); Requests = [Collections.Generic.List[object]]::new(); ReceiptPath = $receiptPath
      CancelInventory = $false; ChangeGroupAfterInventory = $false; ContradictoryInventory = $false; ContradictoryGroupAfterInventory = $false; ResourceNextLink = ''; LockNextLink = ''; LockLevel = 'CanNotDelete'; DeleteThrow = $false; DeletePersists = $false; UnlistedExactLock = $false
    }
    $script:savedEnvironment = @{}
    foreach ($name in @('AZURE_ENV_NAME', 'AZURE_TENANT_ID', 'AZURE_SUBSCRIPTION_ID', 'AZURE_RESOURCE_GROUP')) {
      $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name)
      [Environment]::SetEnvironmentVariable($name, $null)
    }
    Mock Get-MaesterInfrastructureEnvironment -ModuleName Maester-InfrastructureOwnership { $global:InfrastructureTestState.Values }
    Mock Set-MaesterInfrastructureResourceGroup -ModuleName Maester-InfrastructureOwnership {}
    Mock Get-AzCliSubscriptionContext -ModuleName Maester-InfrastructureOwnership {}
    Mock Invoke-MaesterInfrastructureArm -ModuleName Maester-InfrastructureOwnership {
      param($Context, $Method, $Path, $Body)
      $state = $global:InfrastructureTestState
      $state.Requests.Add(@{ Method = $Method; Path = $Path })
      if ($state.ContainsKey('TerminalTarget') -and $Path -ceq $state.TerminalTarget) {
        if ($Method -cne 'GET') { throw 'Terminal verification issued a mutation.' }
        return $state.TerminalResponse
      }
      if ($Method -eq 'PUT') {
        $pending = Get-Content -LiteralPath $state.ReceiptPath -Raw | ConvertFrom-Json -AsHashtable -DateKind String
        if ($pending.state -ne 'Pending' -or $pending.createStatus -ne 0) { throw 'Create occurred before durable pending checkpoint.' }
        if ($state.CreateCanceled) { throw [OperationCanceledException]::new('Synthetic cancellation after dispatch') }
        if ($state.CreateThrow) { throw 'Synthetic timeout' }
        $state.Group = @{ id = $(if ($state.WrongId) { "$($state.GroupId)-other" } else { $state.GroupId }); tags = $Body.tags; properties = @{ provisioningState = 'Succeeded' } }
        if ($state.ArrayCreateId) { $state.Group.id = @($state.Group.id) }
        $state.GetStatus = 200
        return @{ StatusCode = $state.CreateStatus; Value = $state.Group }
      }
      if ($Path -match '/resources\?') {
        $value = @{ value = @($state.ResourceIds | ForEach-Object { @{ id = $_ } }) }
        if ($state.ResourceNextLink -cne '') { $value.nextLink = $state.ResourceNextLink }
        return @{ StatusCode = 200; Value = $value }
      }
      if ($state.CancelInventory -and $Path -match '/locks\?') { throw [OperationCanceledException]::new('Synthetic inventory cancellation') }
      if ($state.ChangeGroupAfterInventory -and $Path -match '/locks\?') {
        $state.Group.id = "$($state.GroupId)-replaced"
      }
      if ($Path -match '/providers/Microsoft.Authorization/locks\?') {
        $value = @{ value = @($state.LockIds | ForEach-Object { @{ id = $_; properties = @{ level = $state.LockLevel } } }) }
        if (-not [object]::Equals($state.LockNextLink, '')) { $value.nextLink = $state.LockNextLink }
        if ($state.ContradictoryInventory) { $value.error = @{ code = 'InternalServerError' } }
        if ($state.ContradictoryGroupAfterInventory) { $state.Group.error = @{ code = 'InternalServerError' } }
        return @{ StatusCode = 200; Value = $value }
      }
      if ($Path -match '/providers/Microsoft.Authorization/locks/') {
        $id = $Path.Split('?')[0]
        if ($Method -eq 'DELETE') {
          $pending = Get-Content -LiteralPath $state.ReceiptPath -Raw | ConvertFrom-Json -AsHashtable -DateKind String
          if ($pending.lockStates[$id] -ne 'PendingRemoval') { throw 'Delete occurred before durable pending checkpoint.' }
          if ($state.DeleteThrow) { throw 'Synthetic delete timeout' }
          if (-not $state.DeletePersists) { $state.LockIds = @($state.LockIds | Where-Object { $_ -ine $id }) }
          return @{ StatusCode = 204; Value = $null }
        }
        if ($id -iin $state.LockIds -or $state.UnlistedExactLock) { return @{ StatusCode = 200; Value = @{ id = $id; properties = @{ level = $state.LockLevel } } } }
        return @{ StatusCode = 404; Value = $null }
      }
      return @{ StatusCode = $state.GetStatus; Value = $state.Group }
    }
    function Assert-UnknownCreateReview {
      $receipt = Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json
      $bytes = [IO.File]::ReadAllBytes($receiptPath)
      $review = $parameters.Clone()
      $review.Remove('ProjectRoot')
      $review.ResourceGroupName = 'rg-fresh'
      $review.OwnershipId = $receipt.ownershipId
      $review.SourceHash = $receipt.sourceHash
      $count = $global:InfrastructureTestState.Requests.Count
      $result = Get-MaesterRecoveryReview @review -Snapshot $bytes
      $result.Status | Should -BeExactly 'Blocked'
      $result.Reason | Should -BeExactly 'UncertainCreate'
      $result.CreateObservation.Status | Should -BeExactly 'Missing'
      $global:InfrastructureTestState.Requests.Count | Should -Be $count
      "$receiptPath.create-observation" | Should -Not -Exist
      (Get-FileHash $receiptPath).Hash.ToLowerInvariant() | Should -BeExactly $result.SnapshotSha256
    }
    function Complete-TestInfrastructure {
      param([switch]$WithLocks)
      Initialize-MaesterInfrastructureOwnership @parameters | Out-Null
      $receipt = Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json -AsHashtable -DateKind String
      $global:InfrastructureTestState.Values.MAESTER_INFRASTRUCTURE_OWNERSHIP_ID = $receipt.ownershipId
      $ids = @($resourceId)
      $locks = @()
      if ($WithLocks) { $ids += $lockId; $locks += $lockId; $global:InfrastructureTestState.LockIds = @($lockId) }
      $global:InfrastructureTestState.Values.MAESTER_OWNED_RESOURCE_IDS = ConvertTo-Json -InputObject $ids -Compress
      $global:InfrastructureTestState.Values.MAESTER_OWNED_LOCK_IDS = ConvertTo-Json -InputObject $locks -Compress
      Complete-MaesterInfrastructureOwnership @parameters
    }
  }
  AfterEach {
    foreach ($name in $savedEnvironment.Keys) { [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name]) }
    Remove-Variable InfrastructureTestState -Scope Global -ErrorAction SilentlyContinue
  }
  Context 'Interrupted infrastructure-only generation switch' {
    BeforeEach {
      Initialize-MaesterInfrastructureOwnership @parameters | Out-Null
      $script:predecessorHash = (Get-FileHash -LiteralPath $receiptPath).Hash
      $script:arm = $global:InfrastructureTestState
      $arm.Group = @{ error = @{ code = 'ResourceGroupNotFound' } }
      $arm.GetStatus = 404
      $arm.Requests.Clear()
      $script:switchParameters = $parameters.Clone()
      $switchParameters.ResourceGroupName = 'rg-fresh'
      $switchParameters.OperatorId = [guid]'33333333-3333-4333-8333-333333333333'
      $switchParameters.SuccessorId = [guid]'44444444-4444-4444-8444-444444444444'
      $switchParameters.ExpiresAt = [datetimeoffset]::UtcNow.AddMinutes(5)
      Mock Assert-MaesterGenerationOperator -ModuleName Maester-InfrastructureOwnership {}
    }

    It 'previews, switches once and creates a distinct successor without changing predecessor bytes' {
      $preview = Invoke-MaesterInfrastructureGenerationSwitch @switchParameters
      $preview.Status | Should -BeExactly 'ApprovalRequired'
      "$receiptPath.generation" | Should -Not -Exist
      (Invoke-MaesterInfrastructureGenerationSwitch @switchParameters -ApprovedPlanHash $preview.PlanHash).Status | Should -BeExactly 'Switched'
      "$receiptPath.generation" | Should -Exist
      $checkpoint = Get-Content -LiteralPath "$receiptPath.generation" -Raw | ConvertFrom-Json -DateKind String
      $checkpoint.operatorId | Should -BeExactly $switchParameters.OperatorId.ToString()
      $checkpoint.expiresUtc | Should -BeExactly $switchParameters.ExpiresAt.ToUniversalTime().ToString('o')
      $arm.Requests.Method | Should -Not -Contain 'PUT'
      $arm.ReceiptPath = "$receiptPath.$($preview.GenerationId)"
      $arm.ReceiptPath | Should -Not -Exist
      (Get-FileHash -LiteralPath $receiptPath).Hash | Should -BeExactly $predecessorHash
      Import-Module (Join-Path $repoRoot 'components/powershell/maester-azd-hooks/Maester-InfrastructureOwnership.psm1')
      (Invoke-MaesterInfrastructureGenerationSwitch @switchParameters -ApprovedPlanHash $preview.PlanHash).Status | Should -BeExactly 'AlreadySwitched'
      (Initialize-MaesterInfrastructureOwnership @parameters).State | Should -BeExactly 'Created'
      (Get-Content -LiteralPath $arm.ReceiptPath -Raw | ConvertFrom-Json).ownershipId | Should -BeExactly $switchParameters.SuccessorId.ToString()
      (Get-FileHash -LiteralPath $receiptPath).Hash | Should -BeExactly $predecessorHash
      { Register-MaesterExternalSetupStarted @parameters } | Should -Throw '*generation-aware setup journal*'
    }

    It 'rejects <case> without switching or submitting a cloud mutation' -ForEach @(
      @{ case='expired approval'; expected='*expires within*' }
      @{ case='different successor'; expected='*no longer matches*' }
      @{ case='operator mismatch'; expected='*operator mismatch*' }
      @{ case='ambiguous 404'; expected='*authoritatively absent*' }
      @{ case='external setup journal'; expected='*separate generation reconciliation*' }
      @{ case='altered source'; expected='*sources differ*' }
    ) {
      $preview = Invoke-MaesterInfrastructureGenerationSwitch @switchParameters
      switch ($case) {
        'expired approval' {
          $switchParameters.ExpiresAt = [datetimeoffset]::UtcNow.AddMinutes(-1)
          # Preview itself must not issue an approval for an expired window.
          $expected = '*expire within*'
        }
        'different successor' { $switchParameters.SuccessorId = [guid]::NewGuid() }
        'operator mismatch' { Mock Assert-MaesterGenerationOperator -ModuleName Maester-InfrastructureOwnership { throw 'operator mismatch' } }
        'ambiguous 404' { $arm.Group = @{ error = @{ code = 'OtherNotFound' } } }
        'external setup journal' { Set-Content (Join-Path (Split-Path $receiptPath) 'maester-setup-ownership.json') '{}' }
        'altered source' { Add-Content (Join-Path $root 'infra/main.bicep') '// changed' }
      }
      if ($case -ceq 'expired approval') {
        { Invoke-MaesterInfrastructureGenerationSwitch @switchParameters } | Should -Throw $expected
      } else {
        { Invoke-MaesterInfrastructureGenerationSwitch @switchParameters -ApprovedPlanHash $preview.PlanHash } | Should -Throw $expected
      }
      "$receiptPath.generation" | Should -Not -Exist
      (Get-FileHash -LiteralPath $receiptPath).Hash | Should -BeExactly $predecessorHash
      $arm.Requests.Method | Should -Not -Contain 'PUT'
    }

    It 'blocks a competing journal writer and can retry after the lock is released' {
      $preview = Invoke-MaesterInfrastructureGenerationSwitch @switchParameters
      $lockPath = Join-Path (Split-Path $receiptPath) 'maester-setup-ownership.json.lock'
      $held = [IO.File]::Open($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
      try {
        { Invoke-MaesterInfrastructureGenerationSwitch @switchParameters -ApprovedPlanHash $preview.PlanHash } | Should -Throw '*external setup lifecycle lock*'
        "$receiptPath.generation" | Should -Not -Exist
      } finally { $held.Dispose() }
      (Invoke-MaesterInfrastructureGenerationSwitch @switchParameters -ApprovedPlanHash $preview.PlanHash).Status | Should -BeExactly 'Switched'
    }

    It 'rejects a late external journal or competing writer before creating the successor' {
      $preview = Invoke-MaesterInfrastructureGenerationSwitch @switchParameters
      $null = Invoke-MaesterInfrastructureGenerationSwitch @switchParameters -ApprovedPlanHash $preview.PlanHash
      $arm.Requests.Clear()
      $journalPath = Join-Path (Split-Path $receiptPath) 'maester-setup-ownership.json'
      $held = [IO.File]::Open("$journalPath.lock", [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
      try { { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw '*external setup lifecycle lock*' }
      finally { $held.Dispose() }
      Set-Content -LiteralPath $journalPath -Value '{}'
      { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw '*separate generation reconciliation*'
      $arm.Requests.Count | Should -Be 0
      "$receiptPath.$($preview.GenerationId)" | Should -Not -Exist
      (Get-FileHash -LiteralPath $receiptPath).Hash | Should -BeExactly $predecessorHash
    }

    It 'rejects a checkpoint whose successor differs from the approved plan' {
      $preview = Invoke-MaesterInfrastructureGenerationSwitch @switchParameters
      $null = Invoke-MaesterInfrastructureGenerationSwitch @switchParameters -ApprovedPlanHash $preview.PlanHash
      $path = "$receiptPath.generation"
      $checkpoint = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -DateKind String
      $checkpoint.generationId = '55555555555545558555555555555555'
      $checkpoint | ConvertTo-Json -Compress | Set-Content -LiteralPath $path
      { Invoke-MaesterInfrastructureGenerationSwitch @switchParameters -ApprovedPlanHash $preview.PlanHash } | Should -Throw
      $arm.ReceiptPath = "$receiptPath.$($checkpoint.generationId)"
      { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw
      $arm.Requests.Method | Should -Not -Contain 'PUT'
    }

    It 'rejects source drift while pinning the successor azd group' {
      $preview = Invoke-MaesterInfrastructureGenerationSwitch @switchParameters
      $null = Invoke-MaesterInfrastructureGenerationSwitch @switchParameters -ApprovedPlanHash $preview.PlanHash
      $arm.ReceiptPath = "$receiptPath.$($preview.GenerationId)"
      $arm.Requests.Clear()
      Mock Set-MaesterInfrastructureResourceGroup -ModuleName Maester-InfrastructureOwnership {
        Add-Content -LiteralPath (Join-Path $ProjectRoot 'infra/main.bicep') '// changed after approval during the azd group pin'
      }
      { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw '*sources*'
      $arm.Requests.Method | Should -Not -Contain 'PUT'
    }

    It 'refuses to open a writable old-schema journal once the generation is committed' {
      $preview = Invoke-MaesterInfrastructureGenerationSwitch @switchParameters
      $null = Invoke-MaesterInfrastructureGenerationSwitch @switchParameters -ApprovedPlanHash $preview.PlanHash
      Import-Module (Join-Path $repoRoot 'components/powershell/maester-azd-hooks/Maester-OwnershipJournal.psm1') -Force
      $binding = @{
        environmentName='fresh'; solutionName='function-app'; tenantId=$parameters.TenantId;
        subscriptionId=$parameters.SubscriptionId; resourceGroupId=$groupId;
        setupClientId='33333333-3333-4333-8333-333333333333'
      }
      {
        $journalSession = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
        try {
          $null=Start-MaesterOwnedOperation -Session $journalSession -Key 'synthetic/review' -Kind GraphAppRoleAssignment -PlanHash ('a'*64) -Ownership Created -Expected @{
            principalId='44444444-4444-4444-8444-444444444444'; resourceId='55555555-5555-4555-8555-555555555555'; appRoleId='66666666-6666-4666-8666-666666666666'
          }
        } finally { $journalSession.Dispose() }
      } | Should -Throw '*generation*'
      (Join-Path (Split-Path $receiptPath) 'maester-setup-ownership.json') | Should -Not -Exist
    }

    It 'preserves a recoverable transition when publication fails before the pointer moves' {
      $preview = Invoke-MaesterInfrastructureGenerationSwitch @switchParameters
      Mock Write-MaesterInfrastructureJson -ModuleName Maester-InfrastructureOwnership { throw 'synthetic publish interruption' }
      { Invoke-MaesterInfrastructureGenerationSwitch @switchParameters -ApprovedPlanHash $preview.PlanHash } | Should -Throw '*publish interruption*'
      "$receiptPath.generation" | Should -Not -Exist
      (Get-FileHash -LiteralPath $receiptPath).Hash | Should -BeExactly $predecessorHash
      $arm.Requests.Method | Should -Not -Contain 'PUT'
    }
  }

  Context 'Completed-down reset and generation-aware setup' {
    BeforeEach {
      Complete-TestInfrastructure
      $script:arm = $global:InfrastructureTestState
      $script:original = (Get-FileHash -LiteralPath $receiptPath).Hash
      $script:reset = $parameters.Clone()
      $reset.ResourceGroupName = 'rg-fresh'
      $reset.OperatorId = [guid]'33333333-3333-4333-8333-333333333333'
      $reset.SuccessorId = [guid]'44444444-4444-4444-8444-444444444444'
      $reset.ExpiresAt = [datetimeoffset]::UtcNow.AddMinutes(5)
      $script:journalBinding = @{
        environmentName='fresh'; solutionName='function-app'; tenantId=$parameters.TenantId
        subscriptionId=$parameters.SubscriptionId; resourceGroupId=$groupId
        setupClientId='33333333-3333-4333-8333-333333333333'
      }
      Mock Assert-MaesterGenerationOperator -ModuleName Maester-InfrastructureOwnership {}
      Import-Module (Join-Path $repoRoot 'components/powershell/maester-azd-hooks/Maester-OwnershipJournal.psm1')
      Import-Module (Join-Path $repoRoot 'components/powershell/maester-azd-hooks/Maester-PreDownCleanup.psm1')
      Mock Get-AzCliSubscriptionContext -ModuleName Maester-PreDownCleanup {}
      Mock Invoke-MaesterCleanupArmRequest -ModuleName Maester-PreDownCleanup { @{StatusCode=404;RawBody='{"error":{"code":"ResourceGroupNotFound"}}'} }
      function Set-TrialAbsent {
        $arm.GetStatus = 404
        $arm.Group = @{ error = @{ code = 'ResourceGroupNotFound' } }
      }
      function Start-TestSuccessor {
        $preview = Invoke-MaesterInfrastructureGenerationSwitch @reset
        $null = Invoke-MaesterInfrastructureGenerationSwitch @reset -ApprovedPlanHash $preview.PlanHash
        $arm.ReceiptPath = "$receiptPath.$($preview.GenerationId)"
        $null = Initialize-MaesterInfrastructureOwnership @parameters
        $arm.Values.MAESTER_INFRASTRUCTURE_OWNERSHIP_ID = $reset.SuccessorId.ToString()
        $null = Complete-MaesterInfrastructureOwnership @parameters
      }
      function Add-TestTerminalArmOperation {
        param([string]$Scope, [switch]$Pending, [switch]$Lock)
        Set-TrialAbsent
        $null = Complete-MaesterInfrastructureDown @parameters
        Start-TestSuccessor
        $registration = Register-MaesterExternalSetupStarted @parameters -ExpectedInfrastructureOwnershipId $reset.SuccessorId
        $journalBinding.infrastructureOwnershipId = $registration.InfrastructureOwnershipId
        $kind = if ($Lock) { 'ResourceLock' } else { 'AzureRoleAssignment' }
        if ($Lock) {
          $id = "$Scope/providers/Microsoft.Authorization/locks/fixture-lock"
          $expected = @{ scope=$Scope; level='CanNotDelete' }
          $exact = @{ lockId=$id }
          $arm.TerminalTarget = "${id}?api-version=2016-09-01"
          $code = 'LockNotFound'
        } else {
          $id = "$Scope/providers/Microsoft.Authorization/roleAssignments/66666666-6666-4666-8666-666666666666"
          $expected = @{ scope=$Scope; principalId='77777777-7777-4777-8777-777777777777';
              roleDefinitionId="/subscriptions/$($parameters.SubscriptionId)/providers/Microsoft.Authorization/roleDefinitions/88888888-8888-4888-8888-888888888888" }
          $exact = @{ roleAssignmentId=$id }
          $arm.TerminalTarget = "${id}?api-version=2022-04-01"
          $code = 'RoleAssignmentNotFound'
        }
        $arm.TerminalResponse = @{ StatusCode=404; Value=@{ error=@{ code=$code } } }
        $journal = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $journalBinding
        try {
          $record = Start-MaesterOwnedOperation -Session $journal -Key 'fixture/arm' -Kind $kind -PlanHash ('a'*64) -Ownership Created -Expected $expected
          if (-not $Pending) {
            $null = Complete-MaesterOwnedOperation -Session $journal -OperationId $record.operationId -ExactIds $exact
            $null = Set-MaesterOwnedOperationState -Session $journal -OperationId $record.operationId -State deleting
            $null = Set-MaesterOwnedOperationState -Session $journal -OperationId $record.operationId -State deleted
          }
        } finally { $journal.Dispose() }
        Set-TrialAbsent
        return Join-Path (Split-Path $receiptPath) "maester-setup-ownership.json.$($reset.SuccessorId.ToString('N'))"
      }
    }

    It 'requires terminal evidence and refuses untyped absence' {
      Set-TrialAbsent
      { Invoke-MaesterInfrastructureGenerationSwitch @reset } | Should -Throw '*terminal evidence*'
      $arm.Group = @{ error = @{ code = 'DifferentNotFound' } }
      { Complete-MaesterInfrastructureDown @parameters } | Should -Throw '*authoritatively absent*'
      "$receiptPath.terminal" | Should -Not -Exist
      "$receiptPath.generation" | Should -Not -Exist
    }

    It 'records terminal down via the actual hook, preserves receipts, and rotates an empty setup generation' {
      Set-TrialAbsent
      $scriptPath = Join-Path $repoRoot 'components/powershell/maester-azd-hooks/Invoke-MaesterDown.ps1'
      (& $scriptPath @parameters -Phase PostDown).Completed | Should -BeTrue
      (Get-FileHash -LiteralPath $receiptPath).Hash | Should -BeExactly $original
      (Complete-MaesterInfrastructureDown @parameters).Status | Should -BeExactly 'AlreadyCompleted'
      { Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $journalBinding } | Should -Throw '*completed down*'
      Start-TestSuccessor
      { Register-MaesterExternalSetupStarted @parameters -ExpectedInfrastructureOwnershipId $reset.OperatorId } | Should -Throw '*no longer selected*'
      $opened = Register-MaesterExternalSetupStarted @parameters -ExpectedInfrastructureOwnershipId $reset.SuccessorId
      $opened.InfrastructureOwnershipId | Should -BeExactly $reset.SuccessorId.ToString()
      { Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $journalBinding } | Should -Throw '*generation*'
      $journalBinding.infrastructureOwnershipId = $opened.InfrastructureOwnershipId
      $journal = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $journalBinding
      try { (Get-MaesterOwnershipJournal -Session $journal).records.Count | Should -Be 0 } finally { $journal.Dispose() }
      $activeJournal = Join-Path (Split-Path $receiptPath) "maester-setup-ownership.json.$($reset.SuccessorId.ToString('N'))"
      $journalHash = (Get-FileHash -LiteralPath $activeJournal).Hash
      Set-TrialAbsent
      (& $scriptPath @parameters -Phase PostDown).Completed | Should -BeTrue
      "$($arm.ReceiptPath).terminal" | Should -Exist
      $archivedBinding = $journalBinding.Clone()
      $reset.SuccessorId = [guid]'55555555-5555-4555-8555-555555555555'
      Start-TestSuccessor
      { Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $archivedBinding -RequireExisting } | Should -Throw '*current ready infrastructure generation*'
      (Get-FileHash -LiteralPath $activeJournal).Hash | Should -BeExactly $journalHash
      (Get-FileHash -LiteralPath $receiptPath).Hash | Should -BeExactly $original
    }

    It 'rejects changed terminal evidence and a runtime outside the generation' {
      Set-TrialAbsent
      $null = Complete-MaesterInfrastructureDown @parameters
      Start-TestSuccessor
      $registration = Register-MaesterExternalSetupStarted @parameters -ExpectedInfrastructureOwnershipId $reset.SuccessorId
      $journalBinding.infrastructureOwnershipId = $registration.InfrastructureOwnershipId
      $journalBinding.runtimeResourceId = "$groupId/providers/Microsoft.Web/sites/other"
      $journalBinding.runtimePrincipalId = '66666666-6666-4666-8666-666666666666'
      { Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $journalBinding } | Should -Throw '*outside the approved infrastructure generation inventory*'
      Add-Content -LiteralPath "$receiptPath.terminal" -Value ' '
      { Resolve-MaesterInfrastructureBinding @parameters } | Should -Throw '*terminal proof differs*'
    }

    It 'refuses to complete a different ownership ID captured before down' {
      Set-TrialAbsent
      { Complete-MaesterInfrastructureDown @parameters -ExpectedOwnershipId $reset.SuccessorId } | Should -Throw '*generation changed*'
      "$receiptPath.terminal" | Should -Not -Exist
    }

    It 'validates terminal evidence before reporting a successful PostDown plan' {
      Set-TrialAbsent
      Set-Content -LiteralPath "$receiptPath.terminal" -Value '{malformed'
      $hook = Join-Path $repoRoot 'components/powershell/maester-azd-hooks/Invoke-MaesterDown.ps1'
      { & $hook @parameters -Phase PostDown -PlanOnly } | Should -Throw
    }

    It 'does not report infrastructure-only completion when external setup is recorded during the PostDown read' {
      Set-TrialAbsent
      Mock Invoke-MaesterCleanupArmRequest -ModuleName Maester-PreDownCleanup {
        $path = $global:InfrastructureTestState.ReceiptPath
        $changedReceipt = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -AsHashtable -DateKind String
        $changedReceipt.externalSetupStarted = $true
        $changedReceipt | ConvertTo-Json -Depth 15 -Compress | Set-Content -LiteralPath $path
        @{StatusCode=404;RawBody='{"error":{"code":"ResourceGroupNotFound"}}'}
      }
      $hook = Join-Path $repoRoot 'components/powershell/maester-azd-hooks/Invoke-MaesterDown.ps1'
      { & $hook @parameters -Phase PostDown } | Should -Throw '*external*'
      "$receiptPath.terminal" | Should -Not -Exist
    }

    It 'does not open a successor for terminal evidence that points to a nonempty journal' {
      Set-TrialAbsent
      $null = Complete-MaesterInfrastructureDown @parameters
      Start-TestSuccessor
      $registration = Register-MaesterExternalSetupStarted @parameters -ExpectedInfrastructureOwnershipId $reset.SuccessorId
      $journalBinding.infrastructureOwnershipId = $registration.InfrastructureOwnershipId
      $journal = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $journalBinding
      try {
        $null = Start-MaesterOwnedOperation -Session $journal -Key 'fixture/role' -Kind GraphAppRoleAssignment -PlanHash ('a'*64) -Ownership Created -Expected @{
          principalId='44444444-4444-4444-8444-444444444444';resourceId='55555555-5555-4555-8555-555555555555';appRoleId='66666666-6666-4666-8666-666666666666'
        }
      } finally { $journal.Dispose() }
      $activeJournal = Join-Path (Split-Path $receiptPath) "maester-setup-ownership.json.$($reset.SuccessorId.ToString('N'))"
      @{
        receiptSha256 = (Get-FileHash -LiteralPath $arm.ReceiptPath).Hash.ToLowerInvariant()
        journalSha256 = (Get-FileHash -LiteralPath $activeJournal).Hash.ToLowerInvariant()
      } | ConvertTo-Json -Compress | Set-Content -LiteralPath "$($arm.ReceiptPath).terminal"
      Set-TrialAbsent
      $reset.SuccessorId = [guid]::NewGuid()
      { Invoke-MaesterInfrastructureGenerationSwitch @reset } | Should -Throw '*journal*'
    }

    It 'retains a nonempty setup journal and does not authorize reset from it' {
      Set-TrialAbsent
      $null = Complete-MaesterInfrastructureDown @parameters
      Start-TestSuccessor
      $registration = Register-MaesterExternalSetupStarted @parameters -ExpectedInfrastructureOwnershipId $reset.SuccessorId
      $journalBinding.infrastructureOwnershipId = $registration.InfrastructureOwnershipId
      $journal = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $journalBinding
      try {
        $null = Start-MaesterOwnedOperation -Session $journal -Key 'fixture/role' -Kind GraphAppRoleAssignment -PlanHash ('a'*64) -Ownership Created -Expected @{
          principalId='44444444-4444-4444-8444-444444444444';resourceId='55555555-5555-4555-8555-555555555555';appRoleId='66666666-6666-4666-8666-666666666666'
        }
      } finally { $journal.Dispose() }
      Set-TrialAbsent
      (Complete-MaesterInfrastructureDown @parameters -JournalBinding $journalBinding).Status | Should -BeExactly 'ExternalEvidenceRequired'
      "$($arm.ReceiptPath).terminal" | Should -Not -Exist
      $reset.SuccessorId = [guid]::NewGuid()
      { Invoke-MaesterInfrastructureGenerationSwitch @reset } | Should -Throw '*terminal evidence*'
    }

    It 'uses fresh exact ARM proof for terminal down, switch and successor create, retaining prior journal bytes' {
      $journalPath = Add-TestTerminalArmOperation -Scope $groupId
      $journalHash = (Get-FileHash -LiteralPath $journalPath).Hash
      $hook = Join-Path $repoRoot 'components/powershell/maester-azd-hooks/Invoke-MaesterDown.ps1'
      (& $hook @parameters -Phase PostDown).GenerationResetStatus | Should -BeExactly 'Completed'
      $terminal = Get-Content -LiteralPath "$($arm.ReceiptPath).terminal" -Raw | ConvertFrom-Json
      $terminal.externalProof | Should -BeExactly 'ScopedArmAbsenceV1'
      $terminal.journalSha256 | Should -BeExactly $journalHash.ToLowerInvariant()
      $reset.SuccessorId = [guid]::NewGuid()
      $preview = Invoke-MaesterInfrastructureGenerationSwitch @reset
      $valid = $arm.TerminalResponse
      $arm.TerminalResponse = @{ StatusCode=200; Value=@{ id=$arm.TerminalTarget.Split('?')[0] } }
      { & $hook @parameters -Phase PostDown -PlanOnly } | Should -Throw '*terminal ARM target*'
      { Invoke-MaesterInfrastructureGenerationSwitch @reset -ApprovedPlanHash $preview.PlanHash } | Should -Throw '*terminal ARM target*'
      $arm.TerminalResponse = $valid
      (Invoke-MaesterInfrastructureGenerationSwitch @reset -ApprovedPlanHash $preview.PlanHash).Status | Should -Be 'Switched'
      $arm.ReceiptPath = "$receiptPath.$($preview.GenerationId)"
      $arm.TerminalResponse = @{ StatusCode=404; Value=@{ error=@{ code='UnknownNotFound' } } }
      { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw '*terminal ARM target*'
      $arm.ReceiptPath | Should -Not -Exist
      $arm.TerminalResponse = $valid
      (Initialize-MaesterInfrastructureOwnership @parameters).State | Should -Be 'Created'
      (Get-FileHash -LiteralPath $journalPath).Hash | Should -BeExactly $journalHash
      @($arm.Requests | Where-Object { $_.Path -ceq $arm.TerminalTarget -and $_.Method -cne 'GET' }).Count | Should -Be 0
    }

    It 'accepts exact deleted ARM lock evidence at a previously recorded resource scope' {
      $null = Add-TestTerminalArmOperation -Scope $resourceId -Lock
      (Complete-MaesterInfrastructureDown @parameters -JournalBinding $journalBinding).Status | Should -Be 'Completed'
    }

    It 'blocks <control> before writing terminal evidence' -ForEach @(
      @{ control='a pending operation'; pending=$true; foreign=$false; status=404; code='RoleAssignmentNotFound' }
      @{ control='a subscription-scoped role'; pending=$false; foreign=$true; status=404; code='RoleAssignmentNotFound' }
      @{ control='an ambiguous 404'; pending=$false; foreign=$false; status=404; code='NotFound' }
      @{ control='a culture-ignorable character in the provider code'; pending=$false; foreign=$false; status=404; code=('RoleAssignmentNotFound'.Insert(4, [string][char] 0x00AD)) }
      @{ control='an array in the provider code'; pending=$false; foreign=$false; status=404; code=@('RoleAssignmentNotFound') }
      @{ control='an access error'; pending=$false; foreign=$false; status=403; code='AuthorizationFailed' }
      @{ control='a partial response'; pending=$false; foreign=$false; status=206; code='RoleAssignmentNotFound' }
    ) {
      $scope = if ($foreign) { "/subscriptions/$($parameters.SubscriptionId)" } else { $groupId }
      $path = Add-TestTerminalArmOperation -Scope $scope -Pending:$pending
      $journalHash = (Get-FileHash -LiteralPath $path).Hash
      $arm.TerminalResponse = @{ StatusCode=$status; Value=@{ error=@{ code=$code } } }
      (Complete-MaesterInfrastructureDown @parameters -JournalBinding $journalBinding).Status | Should -Be 'ExternalEvidenceRequired'
      "$($arm.ReceiptPath).terminal" | Should -Not -Exist
      (Get-FileHash -LiteralPath $path).Hash | Should -BeExactly $journalHash
      if ($pending -or $foreign) { @($arm.Requests | Where-Object Path -CEQ $arm.TerminalTarget).Count | Should -Be 0 }
    }
  }

  Context 'Read-only Pending evidence' {
    BeforeEach {
      $script:arm = $global:InfrastructureTestState
      $arm.CreateStatus = 200
      { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw '*201 Created*'
      $arm.Requests.Clear()
      $arm.ReviewContexts = 0
      Mock Get-AzCliSubscriptionContext -ModuleName Maester-InfrastructureOwnership { $global:InfrastructureTestState.ReviewContexts++ }
      $receipt = Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json
      $script:review = @{
        Snapshot = [IO.File]::ReadAllBytes($receiptPath)
        CreateObservationSnapshot = [IO.File]::ReadAllBytes("$receiptPath.create-observation")
        EnvironmentName = 'fresh'; SolutionName = 'function-app'; ResourceGroupName = 'rg-fresh'
        TenantId = $parameters.TenantId; SubscriptionId = $parameters.SubscriptionId
        OwnershipId = $receipt.ownershipId; SourceHash = $receipt.sourceHash
      }
      $script:original = [Text.Encoding]::UTF8.GetString($review.CreateObservationSnapshot)
      Set-Content (Join-Path (Split-Path $receiptPath) 'maester-setup-ownership.json') 'protected journal'
      function Get-TestEvidence {
        Get-ChildItem $root -File -Recurse -Force | Sort-Object FullName | ForEach-Object {
          "$($_.FullName) $((Get-FileHash -LiteralPath $_.FullName).Hash)"
        }
      }
      $script:before = @(Get-TestEvidence)
    }
    AfterEach {
      @(Get-TestEvidence) | Should -Be $before
      @($arm.Requests | Where-Object Method -ne 'GET').Count | Should -Be 0
    }

    It 'reports the original <case> without promoting Pending or calling ARM' -ForEach @(
      @{ case = 'race'; status = 200; exact = $true }
      @{ case = 'unknown status'; status = $null; exact = $true }
      @{ case = 'wrong ID'; status = 201; exact = $false }
    ) {
      $value = $original | ConvertFrom-Json -AsHashtable
      $value.httpStatus = $status
      $value.returnedExactGroupId = $value.returnedExactOwnershipMarker = $exact
      if ($case -ne 'race') { $review.CreateObservationSnapshot = [Text.Encoding]::UTF8.GetBytes(($value | ConvertTo-Json)) }
      foreach ($attempt in 1..2) {
        $result = Get-MaesterRecoveryReview @review
        $result.Status | Should -BeExactly 'Blocked'
        $result.Reason | Should -BeExactly 'UncertainCreate'
        $result.CreateObservation.Status | Should -BeExactly 'Usable'
        $result.CreateObservation.HttpStatus | Should -Be $status
        $result.CreateObservation.ReturnedExactGroupId | Should -Be $exact
        $result.CreateObservation.ReturnedExactOwnershipMarker | Should -Be $exact
        $result.PSObject.Properties.Name | Should -Not -Contain 'ArmObservation'
      }
      $arm.ReviewContexts | Should -Be 0
      $arm.Requests.Count | Should -Be 0
    }

    It 'withholds claims and reads for <case>' -ForEach @(
      @{ case = 'lost receipt'; expected = 'Orphaned' }
      @{ case = 'created'; expected = 'Orphaned' }
      @{ case = 'wrong environment'; expected = 'Orphaned' }
      @{ case = 'wrong source'; expected = 'Orphaned' }
      @{ case = 'wrong owner'; expected = 'Orphaned' }
      @{ case = 'different bytes'; expected = 'Mismatched' }
      @{ case = 'array' }, @{ case = 'duplicate' }, @{ case = 'extra' }, @{ case = 'missing field' }
      @{ case = 'invalid utf8' }, @{ case = 'empty' }, @{ case = 'oversize' }, @{ case = 'bad digest' }
      @{ case = 'string status' }, @{ case = 'range' }, @{ case = 'schema' }, @{ case = 'claimed proof' }
      @{ case = 'flag type' }, @{ case = 'marker without id' }
    ) {
      $value = $original | ConvertFrom-Json -AsHashtable
      switch ($case) {
        'lost receipt' { $review.Snapshot = $null }
        'created' {
          $obj = [Text.Encoding]::UTF8.GetString($review.Snapshot) | ConvertFrom-Json -AsHashtable -DateKind String
          $obj.state = 'Created'; $obj.createStatus = 201
          $review.Snapshot = [Text.Encoding]::UTF8.GetBytes(($obj | ConvertTo-Json -Depth 6))
        }
        'wrong environment' { $review.EnvironmentName = 'Fresh' }
        'wrong source' { $review.SourceHash = 'e' * 64 }
        'wrong owner' { $review.OwnershipId = [guid]::NewGuid() }
        'different bytes' { $review.Snapshot += [byte]32 }
        'extra' { $value.raw = 'protected-value' }
        'missing field' { $value.Remove('httpStatus') }
        'bad digest' { $value.pendingSha256 = 'not-a-hash' }
        'string status' { $value.httpStatus = '200' }
        range { $value.httpStatus = 600 }
        schema { $value.schemaVersion = 2 }
        'claimed proof' { $value.httpStatus = 201 }
        'flag type' { $value.returnedExactGroupId = 'true' }
        'marker without id' { $value.returnedExactGroupId = $false }
      }
      $json = $value | ConvertTo-Json -Compress
      if ($case -eq 'duplicate') { $json = '{"HTTPSTATUS":200,' + $original.Substring(1) }
      if ($case -eq 'array') { $json = "[$original]" }
      $review.CreateObservationSnapshot = [Text.Encoding]::UTF8.GetBytes($json)
      if ($case -eq 'invalid utf8') { $review.CreateObservationSnapshot = [byte[]]@(255) }
      if ($case -eq 'empty') { $review.CreateObservationSnapshot = [byte[]]::new(0) }
      if ($case -eq 'oversize') { $review.CreateObservationSnapshot = [Text.Encoding]::UTF8.GetBytes($original + (' ' * 4096)) }
      $result = Get-MaesterRecoveryReview @review -ObserveArm -IncludeInterruptedInventory
      $result.Status | Should -BeExactly 'Blocked'
      $result.CreateObservation.Status | Should -BeExactly ($expected ?? 'Malformed')
      $result.CreateObservation.PSObject.Properties.Name | Should -Be @('Status')
      ($result | ConvertTo-Json) | Should -Not -Match 'protected-value|ArmObservation|ObservedInventory'
      $arm.ReviewContexts | Should -Be 0
      $arm.Requests.Count | Should -Be 0
    }

    It 'keeps the later <case> distinct from the original race' -ForEach @(
      @{ case = 'match'; marker = 'Match' }, @{ case = 'changed'; marker = 'Mismatch' }
      @{ case = 'untagged'; marker = 'Missing' }, @{ case = 'absent'; outcome = 'GroupAbsent' }
      @{ case = 'other target' }, @{ case = 'null target' }, @{ case = 'mixed 404' }, @{ case = 'generic 404' }
      @{ case = 'error' }, @{ case = 'bad marker' }, @{ case = 'wrong id' }, @{ case = 'forbidden' }
    ) {
      switch ($case) {
        changed { $arm.Group.tags['maester-ownership-id'] = 'different' }
        untagged { $arm.Group.Remove('tags') }
        'bad marker' { $arm.Group.tags['maester-ownership-id'] = @('untrusted') }
        'wrong id' { $arm.Group.id += '-other' }
        error { $arm.Group.error = @{ code = 'Synthetic'; message = 'protected-value' } }
        forbidden { $arm.GetStatus = 403 }
        default {
          if ($case -ne 'match') {
            $arm.GetStatus = 404
            $arm.Group = @{error = @{code = 'ResourceGroupNotFound'; target = $groupId}}
            if ($case -eq 'other target') { $arm.Group.error.target += '-other' }
            if ($case -eq 'null target') { $arm.Group.error.target = $null }
            if ($case -eq 'mixed 404') { $arm.Group.id = $groupId }
            if ($case -eq 'generic 404') { $arm.Group.error.code = 'NotFound' }
          }
        }
      }
      foreach ($attempt in 1..2) {
        $result = Get-MaesterRecoveryReview @review -ObserveArm -IncludeInterruptedInventory
        $result.Status | Should -BeExactly 'Blocked'
        $result.Reason | Should -BeExactly 'UncertainCreate'
        $result.CreateObservation.HttpStatus | Should -Be 200
        $result.CreateObservation.ReturnedExactOwnershipMarker | Should -BeTrue
        if ($marker) {
          $result.ArmObservation | Should -BeExactly 'UnclassifiedGroup'
          $result.ArmMarker | Should -BeExactly $marker
        } else {
          $result.ArmObservation | Should -BeExactly ($outcome ?? 'Unresolved')
          $result.PSObject.Properties.Name | Should -Not -Contain 'ArmMarker'
        }
        ($result | ConvertTo-Json) | Should -Not -Match 'protected-value|ObservedInventory'
        $arm.ReviewContexts | Should -Be $attempt
        $arm.Requests.Count | Should -Be $attempt
        $arm.Requests[-1].Path | Should -BeExactly "$groupId`?api-version=2021-04-01"
      }
    }
  }


  It 'observes ARM using only GET and keeps <scenario> blocked' -ForEach @(
    @{ scenario = 'same'; observation = 'ListedIdsMatch' }
    @{ scenario = 'extra'; observation = 'ResourceDrift' }
    @{ scenario = 'missing'; observation = 'ResourceDrift' }
    @{ scenario = 'partial'; observation = 'Unresolved' }
    @{ scenario = 'lock'; observation = 'LockDrift' }
    @{ scenario = 'absent'; observation = 'GroupAbsent' }
    @{ scenario = 'other404'; observation = 'Unresolved' }
  ) {
    Complete-TestInfrastructure
    $receipt = Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json
    $review = $parameters.Clone()
    $review.Remove('ProjectRoot')
    $review.ResourceGroupName = 'rg-fresh'
    $review.SourceHash = $receipt.sourceHash
    $review.OwnershipId = $receipt.ownershipId
    $review.Snapshot = [IO.File]::ReadAllBytes($receiptPath)
    $arm = $global:InfrastructureTestState
    $arm.Requests.Clear()
    switch ($scenario) {
      extra { $arm.ResourceIds += "$groupId/providers/Microsoft.Storage/storageAccounts/stother" }
      missing { $arm.ResourceIds = @() }
      partial { $arm.ResourceNextLink = 'https://example.invalid/' }
      lock { $arm.LockIds = @($lockId) }
      absent { $arm.GetStatus = 404; $arm.Group = @{ error = @{ code = 'ResourceGroupNotFound' } } }
      other404 { $arm.GetStatus = 404; $arm.Group = $null }
    }
    $result = Get-MaesterRecoveryReview @review -ObserveArm
    $result.Status | Should -BeExactly 'Blocked'
    $result.ArmObservation | Should -BeExactly $observation
    $arm.Requests.Count | Should -BeGreaterThan 0
    foreach ($request in $arm.Requests) { $request.Method | Should -BeExactly 'GET' }
  }

  It 'reviews interrupted inventory <scenario> twice without replay or receipt changes' -ForEach @(
    @{ scenario = 'complete'; expected = 'InterruptedInventoryObserved'; reads = 4 }
    @{ scenario = 'empty'; expected = 'InterruptedInventoryObserved'; reads = 4 }
    @{ scenario = 'paged'; expected = 'Unresolved'; reads = 3 }
    @{ scenario = 'bad-continuation'; expected = 'Unresolved'; reads = 3 }
    @{ scenario = 'canceled'; expected = 'Unresolved'; reads = 3 }
    @{ scenario = 'unbound'; expected = 'Unresolved'; reads = 2 }
    @{ scenario = 'wrong-lock-type'; expected = 'Unresolved'; reads = 3 }
    @{ scenario = 'oversized'; expected = 'Unresolved'; reads = 3 }
    @{ scenario = 'changed-group'; expected = 'Unresolved'; reads = 4 }
    @{ scenario = 'contradictory-inventory'; expected = 'Unresolved'; reads = 3 }
    @{ scenario = 'contradictory-group'; expected = 'Unresolved'; reads = 4 }
    @{ scenario = 'contradictory-initial-group'; expected = 'Unresolved'; reads = 1 }
    @{ scenario = 'pending'; expected = 'UnclassifiedGroup'; reads = 1 }
    @{ scenario = 'missing'; expected = $null; reads = 0 }
  ) {
    $arm = $global:InfrastructureTestState
    if ($scenario -eq 'pending') { $arm.CreateStatus = 200 }
    if ($scenario -eq 'pending') { { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw }
    else { Initialize-MaesterInfrastructureOwnership @parameters | Out-Null }
    $snapshot = [IO.File]::ReadAllBytes($receiptPath)
    $digest = (Get-FileHash -LiteralPath $receiptPath).Hash
    $receipt = Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json
    $group = $arm.Group.Clone()
    $group.tags = $arm.Group.tags.Clone()
    $arm.LockIds = @($lockId)
    switch ($scenario) {
      empty { $arm.ResourceIds = @(); $arm.LockIds = @() }
      paged { $arm.LockNextLink = 'https://example.invalid/next' }
      'bad-continuation' { $arm.LockNextLink = $false }
      canceled { $arm.CancelInventory = $true }
      unbound { $arm.ResourceIds = @("$groupId-foreign/providers/Microsoft.Storage/storageAccounts/other") }
      'wrong-lock-type' { $arm.LockIds = @($resourceId) }
      oversized { $arm.ResourceIds = @(1..256 | ForEach-Object { "$groupId/providers/Microsoft.Storage/storageAccounts/st$_" }) }
      'changed-group' { $arm.ChangeGroupAfterInventory = $true }
      'contradictory-inventory' { $arm.ContradictoryInventory = $true }
      'contradictory-group' { $arm.ContradictoryGroupAfterInventory = $true }
      'contradictory-initial-group' { $group.error = @{ code = 'InternalServerError' } }
      missing { $snapshot = $null }
    }
    $review = @{
      Snapshot = $snapshot; EnvironmentName = $parameters.EnvironmentName; SolutionName = $parameters.SolutionName
      TenantId = $parameters.TenantId; SubscriptionId = $parameters.SubscriptionId; ResourceGroupName = 'rg-fresh'
      OwnershipId = $receipt.ownershipId; SourceHash = $receipt.sourceHash
    }
    foreach ($attempt in 1..2) {
      $arm.Group = $group.Clone()
      $arm.Group.tags = $group.tags.Clone()
      $arm.Requests.Clear()
      $result = Get-MaesterRecoveryReview @review -ObserveArm -IncludeInterruptedInventory
      $result.Status | Should -BeExactly 'Blocked'
      $reason = switch ($scenario) { pending { 'UncertainCreate' }; missing { 'MissingReceipt' }; default { 'IncompleteInventory' } }
      $result.Reason | Should -BeExactly $reason
      $result.ArmObservation | Should -BeExactly $expected
      if ($expected -eq 'InterruptedInventoryObserved') {
        $result.ObservedInventory.Classification | Should -BeExactly 'Unclassified'
        $result.ObservedInventory.ResourceIds | Should -Be @($arm.ResourceIds)
        $result.ObservedInventory.LockIds | Should -Be @($arm.LockIds)
        $arm.Requests[0].Path | Should -BeExactly $arm.Requests[3].Path
      } else {
        $result.PSObject.Properties.Name | Should -Not -Contain 'ObservedInventory'
      }
      $arm.Requests.Count | Should -Be $reads
      foreach ($request in $arm.Requests) { $request.Method | Should -BeExactly 'GET' }
      (Get-FileHash -LiteralPath $receiptPath).Hash | Should -BeExactly $digest
      "$receiptPath.generation" | Should -Not -Exist
      "$receiptPath.terminal" | Should -Not -Exist
    }
  }

  It 'reviews <state> twice without replay or checkpoint changes' -ForEach @(
    @{ state = 'Pending'; reason = 'UncertainCreate' }
    @{ state = 'Created'; reason = 'IncompleteInventory' }
    @{ state = 'Ready'; reason = 'RequiresJournalAndProviderReview' }
  ) {
    if ($state -eq 'Pending') {
      $global:InfrastructureTestState.CreateThrow = $true
      { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw
    } elseif ($state -eq 'Ready') {
      Complete-TestInfrastructure
    } else {
      Initialize-MaesterInfrastructureOwnership @parameters | Out-Null
    }
    $global:InfrastructureTestState.Requests.Clear()
    $receipt = Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json
    $review = $parameters.Clone()
    $review.Remove('ProjectRoot')
    $review.ResourceGroupName = 'rg-fresh'
    $review.SourceHash = $receipt.sourceHash
    $review.OwnershipId = $receipt.ownershipId
    $snapshot = [IO.File]::ReadAllBytes($receiptPath)
    $digest = (Get-FileHash -LiteralPath $receiptPath).Hash
    foreach ($attempt in 1..2) {
      $result = Get-MaesterRecoveryReview @review -Snapshot $snapshot
      $result.Status | Should -BeExactly 'Blocked'
      $result.Reason | Should -BeExactly $reason
      $result.SnapshotSha256 | Should -Be $digest
    }
    (Get-MaesterRecoveryReview @review -Snapshot $null).Reason | Should -Be 'MissingReceipt'
    (Get-MaesterRecoveryReview @review -Snapshot @(123)).Reason | Should -Be 'InvalidOrMismatchedReceipt'
    $review.OwnershipId = [guid]::NewGuid()
    (Get-MaesterRecoveryReview @review -Snapshot $snapshot).Reason | Should -Be 'EvidenceConflict'
    $review.EnvironmentName = 'Fresh'
    (Get-MaesterRecoveryReview @review -Snapshot $snapshot).Reason | Should -Be 'InvalidOrMismatchedReceipt'
    $global:InfrastructureTestState.Requests.Count | Should -Be 0
    (Get-FileHash -LiteralPath $receiptPath).Hash | Should -Be $digest
  }


  It 'checkpoints absence and exact HTTP 201 before owning a newly created group' {
    $result = Initialize-MaesterInfrastructureOwnership @parameters
    $result.Owned | Should -BeTrue
    $receipt = Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json -AsHashtable -DateKind String
    $receipt.state | Should -BeExactly 'Created'
    $receipt.createStatus | Should -Be 201
    $receipt.preexistenceStatus | Should -Be 404
    $receipt.binding.resourceGroupId | Should -BeExactly $groupId
    $global:InfrastructureTestState.Group.tags['azd-env-name'] | Should -BeExactly 'fresh'
    $receipt.Keys | Should -Not -Contain 'setupClientId'
    (Test-MaesterInfrastructureOwnership @parameters).SafeToDelete | Should -BeFalse
  }

  It 'never adopts or PUTs a previously existing group even with template-looking names and tags' {
    $global:InfrastructureTestState.GetStatus = 200
    $global:InfrastructureTestState.Group = @{ id = $groupId; tags = @{ workload = 'maester'; environment = 'fresh' } }
    (Initialize-MaesterInfrastructureOwnership @parameters).Owned | Should -BeFalse
    Test-Path -LiteralPath $receiptPath | Should -BeFalse
    Should -Invoke Invoke-MaesterInfrastructureArm -ModuleName Maester-InfrastructureOwnership -Times 0 -Exactly -ParameterFilter { $Method -eq 'PUT' }
    (Test-MaesterInfrastructureOwnership @parameters).SafeToDelete | Should -BeFalse
  }

  It 'does not create after unknown preexistence HTTP <status>' -ForEach @(@{ status = 400 }, @{ status = 401 }, @{ status = 403 }, @{ status = 429 }, @{ status = 500 }) {
    $global:InfrastructureTestState.GetStatus = $status
    { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw '*prove*absent*'
    Should -Invoke Invoke-MaesterInfrastructureArm -ModuleName Maester-InfrastructureOwnership -Times 0 -Exactly -ParameterFilter { $Method -eq 'PUT' }
  }

  It 'does not pin, journal or create after an ambiguous first HTTP 404: <case>' -ForEach @(
    @{ case = 'missing body'; body = $null }
    @{ case = 'authorization error'; body = @{ error = @{ code = 'AuthorizationFailed' } } }
    @{ case = 'generic resource error'; body = @{ error = @{ code = 'ResourceNotFound' } } }
    @{ case = 'array-wrapped error code'; body = @{ error = @{ code = @('ResourceGroupNotFound') } } }
  ) {
    $global:InfrastructureTestState.Group = $body
    { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw '*prove*absent*'
    Test-Path -LiteralPath $receiptPath | Should -BeFalse
    Should -Invoke Set-MaesterInfrastructureResourceGroup -ModuleName Maester-InfrastructureOwnership -Times 0 -Exactly
    Should -Invoke Invoke-MaesterInfrastructureArm -ModuleName Maester-InfrastructureOwnership -Times 0 -Exactly -ParameterFilter { $Method -eq 'PUT' }
  }

  It 'leaves HTTP <status> create outcomes pending and refuses a query-based recovery' -ForEach @(@{ status = 200 }, @{ status = 202 }, @{ status = 204 }, @{ status = 409 }, @{ status = 500 }, @{ status = '201' }) {
    $global:InfrastructureTestState.CreateStatus = $status
    { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw '*201 Created*'
    (Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json).state | Should -BeExactly 'Pending'
    $pendingHash = (Get-FileHash -LiteralPath $receiptPath).Hash.ToLowerInvariant()
    $observationPath = "$receiptPath.create-observation"
    $observation = Get-Content -LiteralPath $observationPath -Raw | ConvertFrom-Json
    $observation.pendingSha256 | Should -BeExactly $pendingHash
    if ($status -is [int]) { $observation.httpStatus | Should -Be $status }
    else { ($null -eq $observation.httpStatus) | Should -BeTrue }
    $observation.returnedExactGroupId | Should -BeTrue
    $observation.returnedExactOwnershipMarker | Should -BeTrue
    $observationHash = (Get-FileHash -LiteralPath $observationPath).Hash
    { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw '*unresolved pending*'
    { Complete-MaesterInfrastructureOwnership @parameters } | Should -Throw '*Unresolved*'
    (Test-MaesterInfrastructureOwnership @parameters).SafeToDelete | Should -BeFalse
    (Get-FileHash -LiteralPath $receiptPath).Hash.ToLowerInvariant() | Should -BeExactly $pendingHash
    (Get-FileHash -LiteralPath $observationPath).Hash | Should -BeExactly $observationHash
    Should -Invoke Invoke-MaesterInfrastructureArm -ModuleName Maester-InfrastructureOwnership -Times 1 -Exactly -ParameterFilter { $Method -eq 'PUT' }
  }

  It 'leaves a timeout or wrong returned resource ID unresolved' -ForEach @(@{ timeout = $true; wrong = $false }, @{ timeout = $false; wrong = $true }) {
    $global:InfrastructureTestState.CreateThrow = $timeout
    $global:InfrastructureTestState.WrongId = $wrong
    { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw
    (Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json).state | Should -BeExactly 'Pending'
    if ($timeout) { Assert-UnknownCreateReview }
    else {
      $raw = Get-Content -LiteralPath "$receiptPath.create-observation" -Raw
      $observation = $raw | ConvertFrom-Json
      $observation.httpStatus | Should -Be 201
      $observation.returnedExactGroupId | Should -BeFalse
      $observation.returnedExactOwnershipMarker | Should -BeFalse
      $raw | Should -Not -Match ([regex]::Escape("$groupId-other"))
    }
    (Test-MaesterInfrastructureOwnership @parameters).SafeToDelete | Should -BeFalse
  }

  It 'preserves pending evidence without replay after a canceled create' {
    $global:InfrastructureTestState.CreateCanceled = $true
    { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw '*cancellation after dispatch*'
    Assert-UnknownCreateReview
    (Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json).state | Should -BeExactly 'Pending'
    "$receiptPath.create-observation" | Should -Not -Exist
    $digest = (Get-FileHash -LiteralPath $receiptPath).Hash
    $global:InfrastructureTestState.Requests.Clear()
    { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw '*unresolved pending*'
    $global:InfrastructureTestState.Requests.Count | Should -Be 0
    (Get-FileHash -LiteralPath $receiptPath).Hash | Should -BeExactly $digest
    Should -Invoke Invoke-MaesterInfrastructureArm -ModuleName Maester-InfrastructureOwnership -Times 1 -Exactly -ParameterFilter { $Method -eq 'PUT' }
  }

  It 'does not query or create when a create observation has lost its original receipt' {
    $global:InfrastructureTestState.CreateStatus = 200
    { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw '*201 Created*'
    $observationPath = "$receiptPath.create-observation"
    $hash = (Get-FileHash -LiteralPath $observationPath).Hash
    Remove-Item -LiteralPath $receiptPath
    $global:InfrastructureTestState.Requests.Clear()
    { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw '*without its original receipt*'
    $global:InfrastructureTestState.Requests.Count | Should -Be 0
    $receiptPath | Should -Not -Exist
    (Get-FileHash -LiteralPath $observationPath).Hash | Should -BeExactly $hash
  }

  It 'preserves the pending receipt if an observation checkpoint fails' {
    $global:InfrastructureTestState.CreateStatus = 200
    Mock Write-MaesterInfrastructureJson -ModuleName Maester-InfrastructureOwnership -ParameterFilter { $Path.EndsWith('.create-observation') } {
      throw 'Synthetic observation checkpoint failure'
    }
    Mock Write-MaesterInfrastructureJson -ModuleName Maester-InfrastructureOwnership {
      $Value | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $Path
    }
    { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw '*observation could not be saved*'
    Assert-UnknownCreateReview
    (Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json).state | Should -BeExactly 'Pending'
    { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw '*unresolved pending*'
    Should -Invoke Invoke-MaesterInfrastructureArm -ModuleName Maester-InfrastructureOwnership -Times 1 -Exactly -ParameterFilter { $Method -eq 'PUT' }
  }

  It 'does not create when the pending checkpoint fails' {
    Mock Write-MaesterInfrastructureReceipt -ModuleName Maester-InfrastructureOwnership { throw 'Synthetic disk failure' }
    { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw '*disk failure*'
    Should -Invoke Invoke-MaesterInfrastructureArm -ModuleName Maester-InfrastructureOwnership -Times 0 -Exactly -ParameterFilter { $Method -eq 'PUT' }
  }

  It 'retains pending evidence when the 201 checkpoint fails' {
    Mock Write-MaesterInfrastructureReceipt -ModuleName Maester-InfrastructureOwnership {
      param($Session, $Receipt)
      if ($Receipt.state -eq 'Created') { throw 'Synthetic final checkpoint failure' }
      $Receipt | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $Session.path
    }
    { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw '*checkpoint failure*'
    Assert-UnknownCreateReview
    (Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json).state | Should -BeExactly 'Pending'
  }

  It 'completes only exact declared outputs and allows matching live resources' {
    Complete-TestInfrastructure
    $result = Test-MaesterInfrastructureOwnership @parameters
    $result.SafeToDelete | Should -BeTrue
    $result.OwnedResourceIds | Should -Be @($resourceId)
    $result.DeletionWarning | Should -Match 'all their child resources and data'
    (Resolve-MaesterInfrastructureBinding @parameters).ResourceGroupId | Should -BeExactly $groupId
  }

  It 'preserves proven Automation runbook and schedule IDs across ordinary and runtime-only repeat outputs' -ForEach @(@{ runtimeOnly = $false }, @{ runtimeOnly = $true }) {
    $parameters.SolutionName = 'automation-account'
    Initialize-MaesterInfrastructureOwnership @parameters | Out-Null
    $receipt = Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json -AsHashtable -DateKind String
    $accountId = "$groupId/providers/Microsoft.Automation/automationAccounts/aa-fresh"
    $runtimeId = "$accountId/runtimeEnvironments/maester-pwsh76"
    $runbookId = "$accountId/runbooks/maester-runbook"
    $scheduleId = "$accountId/schedules/maester-weekly-sunday"
    $original = @($resourceId, $accountId, $runtimeId, $runbookId, $scheduleId, $lockId)
    $global:InfrastructureTestState.Values.MAESTER_INFRASTRUCTURE_OWNERSHIP_ID = $receipt.ownershipId
    $global:InfrastructureTestState.Values.MAESTER_OWNED_RESOURCE_IDS = ConvertTo-Json -InputObject $original -Compress
    $global:InfrastructureTestState.Values.MAESTER_OWNED_LOCK_IDS = ConvertTo-Json -InputObject @($lockId) -Compress
    Complete-MaesterInfrastructureOwnership @parameters
    $subset = @($resourceId, $accountId, $runtimeId, $lockId); $subsetLocks = @($lockId)
    if ($runtimeOnly) { $subset = @($runtimeId); $subsetLocks = @() }
    $global:InfrastructureTestState.Values.MAESTER_OWNED_RESOURCE_IDS = ConvertTo-Json -InputObject $subset -Compress
    $global:InfrastructureTestState.Values.MAESTER_OWNED_LOCK_IDS = ConvertTo-Json -InputObject $subsetLocks -Compress
    Complete-MaesterInfrastructureOwnership @parameters
    $after = Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json -AsHashtable -DateKind String
    $after.resourceIds | Should -Be $original
    $after.lockIds | Should -Be @($lockId)
    $after.lockStates[$lockId] | Should -BeExactly 'Present'
  }

  It 'rejects duplicate or unproven repeat-output IDs while retaining the original receipt' -ForEach @(@{ addedId = 'foreign' }, @{ addedId = 'duplicate' }) {
    Complete-TestInfrastructure
    $before = Get-Content -LiteralPath $receiptPath -Raw
    $ids = if ($addedId -eq 'foreign') { @($resourceId, "$groupId/providers/Microsoft.Storage/storageAccounts/foreign") } else { @($resourceId, $resourceId) }
    $global:InfrastructureTestState.Values.MAESTER_OWNED_RESOURCE_IDS = ConvertTo-Json -InputObject $ids -Compress
    { Complete-MaesterInfrastructureOwnership @parameters } | Should -Throw
    (Get-Content -LiteralPath $receiptPath -Raw) | Should -BeExactly $before
  }

  It 'durably marks external setup before it starts and never resets the marker on repeated completion' {
    Complete-TestInfrastructure
    (Resolve-MaesterInfrastructureBinding @parameters).ExternalSetupStarted | Should -BeFalse
    (Register-MaesterExternalSetupStarted @parameters).Tracked | Should -BeTrue
    (Resolve-MaesterInfrastructureBinding @parameters).ExternalSetupStarted | Should -BeTrue
    Complete-MaesterInfrastructureOwnership @parameters
    (Resolve-MaesterInfrastructureBinding @parameters).ExternalSetupStarted | Should -BeTrue
    Register-MaesterExternalSetupStarted @parameters | Out-Null
    (Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json -AsHashtable -DateKind String).externalSetupStarted | Should -BeTrue
  }

  It 'reports untracked legacy setup without manufacturing infrastructure ownership' {
    (Register-MaesterExternalSetupStarted @parameters).Tracked | Should -BeFalse
    Test-Path -LiteralPath $receiptPath | Should -BeFalse
    (Test-MaesterInfrastructureOwnership @parameters).SafeToDelete | Should -BeFalse
  }

  It 'blocks external setup when its started checkpoint fails or infrastructure is incomplete' {
    Initialize-MaesterInfrastructureOwnership @parameters | Out-Null
    { Register-MaesterExternalSetupStarted @parameters } | Should -Throw '*Complete infrastructure ownership*'
    Complete-TestInfrastructure
    Mock Write-MaesterInfrastructureReceipt -ModuleName Maester-InfrastructureOwnership { throw 'Synthetic marker checkpoint failure' }
    { Register-MaesterExternalSetupStarted @parameters } | Should -Throw '*marker checkpoint failure*'
    (Resolve-MaesterInfrastructureBinding @parameters).ExternalSetupStarted | Should -BeFalse
  }

  It 'rejects a matching-name foreign resource without ever blessing the ARM inventory' {
    Complete-TestInfrastructure
    $global:InfrastructureTestState.ResourceIds += "$groupId/providers/Microsoft.Storage/storageAccounts/stmaesterforeign"
    $result = Test-MaesterInfrastructureOwnership @parameters
    $result.SafeToDelete | Should -BeFalse
    $result.SafeToUnlock | Should -BeFalse
    $result.BlockingReason | Should -Match 'Unowned resource'
    (Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json).resourceIds | Should -Be @($resourceId)
  }

  It 'rejects foreign locks, changed lock levels, and incomplete inventories' -ForEach @(
    @{ mutation = 'foreignLock' }, @{ mutation = 'lockLevel' }, @{ mutation = 'resourcePage' }, @{ mutation = 'lockPage' }
  ) {
    Complete-TestInfrastructure -WithLocks
    switch ($mutation) {
      foreignLock { $global:InfrastructureTestState.LockIds += "$groupId/providers/Microsoft.Authorization/locks/lock-cannot-delete-storage" }
      lockLevel { $global:InfrastructureTestState.LockLevel = 'ReadOnly' }
      resourcePage { $global:InfrastructureTestState.ResourceNextLink = 'https://management.azure.com/next' }
      lockPage { $global:InfrastructureTestState.LockNextLink = 'https://management.azure.com/next' }
    }
    (Test-MaesterInfrastructureOwnership @parameters).SafeToUnlock | Should -BeFalse
  }

  It 'requires exact separate lock approval and records each verified removal' {
    Complete-TestInfrastructure -WithLocks
    $plan = Test-MaesterInfrastructureOwnership @parameters
    $plan.SafeToDelete | Should -BeFalse
    $plan.SafeToUnlock | Should -BeTrue
    { Unlock-MaesterInfrastructureLocks @parameters -ApprovedPlanHash ('0' * 64) } | Should -Throw '*plan changed*'
    Should -Invoke Invoke-MaesterInfrastructureArm -ModuleName Maester-InfrastructureOwnership -Times 0 -Exactly -ParameterFilter { $Method -eq 'DELETE' }
    (Unlock-MaesterInfrastructureLocks @parameters -ApprovedPlanHash $plan.PlanHash).SafeToDelete | Should -BeTrue
    (Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json -AsHashtable -DateKind String).lockStates[$lockId] | Should -BeExactly 'Removed'
    Should -Invoke Invoke-MaesterInfrastructureArm -ModuleName Maester-InfrastructureOwnership -Times 1 -Exactly -ParameterFilter { $Method -eq 'DELETE' }
  }

  It 'does not delete an exact-GET lock absent from the approved list or previously removed' -ForEach @(@{ lockState = 'Present' }, @{ lockState = 'Removed' }) {
    Complete-TestInfrastructure -WithLocks
    $receipt = Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json -AsHashtable -DateKind String
    $receipt.lockStates[$lockId] = $lockState
    $receipt | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $receiptPath
    $global:InfrastructureTestState.LockIds = @()
    $global:InfrastructureTestState.UnlistedExactLock = $true
    $plan = Test-MaesterInfrastructureOwnership @parameters
    $plan.PresentOwnedLockIds.Count | Should -Be 0
    { Unlock-MaesterInfrastructureLocks @parameters -ApprovedPlanHash $plan.PlanHash } | Should -Throw '*not present in the approved*'
    Should -Invoke Invoke-MaesterInfrastructureArm -ModuleName Maester-InfrastructureOwnership -Times 0 -Exactly -ParameterFilter { $Method -eq 'DELETE' }
    (Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json -AsHashtable -DateKind String).lockStates[$lockId] | Should -BeExactly $lockState
  }

  It 'keeps unknown lock removal pending and safely reconciles exact absence' {
    Complete-TestInfrastructure -WithLocks
    $plan = Test-MaesterInfrastructureOwnership @parameters
    $global:InfrastructureTestState.DeleteThrow = $true
    { Unlock-MaesterInfrastructureLocks @parameters -ApprovedPlanHash $plan.PlanHash } | Should -Throw '*timeout*'
    (Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json -AsHashtable -DateKind String).lockStates[$lockId] | Should -BeExactly 'PendingRemoval'
    $global:InfrastructureTestState.LockIds = @()
    $retry = Test-MaesterInfrastructureOwnership @parameters
    $retry.SafeToDelete | Should -BeFalse
    (Unlock-MaesterInfrastructureLocks @parameters -ApprovedPlanHash $retry.PlanHash).SafeToDelete | Should -BeTrue
    Should -Invoke Invoke-MaesterInfrastructureArm -ModuleName Maester-InfrastructureOwnership -Times 1 -Exactly -ParameterFilter { $Method -eq 'DELETE' }
  }

  It 'does not clear pending or removed lock history by repeating completion' -ForEach @(@{ state = 'PendingRemoval' }, @{ state = 'Removed' }) {
    Complete-TestInfrastructure -WithLocks
    $receipt = Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json -AsHashtable -DateKind String
    $receipt.lockStates[$lockId] = $state
    $receipt | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $receiptPath
    Complete-MaesterInfrastructureOwnership @parameters
    (Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json -AsHashtable -DateKind String).lockStates[$lockId] | Should -BeExactly $state
    if ($state -eq 'PendingRemoval') {
      $global:InfrastructureTestState.LockIds = @()
      (Test-MaesterInfrastructureOwnership @parameters).SafeToDelete | Should -BeFalse
    } else {
      (Test-MaesterInfrastructureOwnership @parameters).BlockingReason | Should -Match 'recreated'
    }
  }

  It 'never reports an accepted delete as absence when the lock remains live' {
    Complete-TestInfrastructure -WithLocks
    $plan = Test-MaesterInfrastructureOwnership @parameters
    $global:InfrastructureTestState.DeletePersists = $true
    { Unlock-MaesterInfrastructureLocks @parameters -ApprovedPlanHash $plan.PlanHash } | Should -Throw '*not verified absent*'
    (Test-MaesterInfrastructureOwnership @parameters).SafeToDelete | Should -BeFalse
  }

  It 'rejects a recreated RG or a recreated removed lock' {
    Complete-TestInfrastructure -WithLocks
    $plan = Test-MaesterInfrastructureOwnership @parameters
    Unlock-MaesterInfrastructureLocks @parameters -ApprovedPlanHash $plan.PlanHash | Out-Null
    $global:InfrastructureTestState.LockIds = @($lockId)
    (Test-MaesterInfrastructureOwnership @parameters).BlockingReason | Should -Match 'recreated'
    $global:InfrastructureTestState.Group.tags['maester-ownership-id'] = [guid]::NewGuid().ToString()
    (Test-MaesterInfrastructureOwnership @parameters).SafeToDelete | Should -BeFalse
  }

  It 'rejects stale outputs and a changed source binding' {
    Initialize-MaesterInfrastructureOwnership @parameters | Out-Null
    $global:InfrastructureTestState.Values.MAESTER_INFRASTRUCTURE_OWNERSHIP_ID = [guid]::NewGuid().ToString()
    { Complete-MaesterInfrastructureOwnership @parameters } | Should -Throw '*incarnation*'
    Add-Content (Join-Path $root 'infra/main.bicep') '// changed'
    { Complete-MaesterInfrastructureOwnership @parameters } | Should -Throw '*source changed*'
  }

  It 'rejects out-of-group or duplicate declared IDs and unexpected fields' -ForEach @(@{ mutation = 'foreign' }, @{ mutation = 'duplicate' }, @{ mutation = 'field' }) {
    Complete-TestInfrastructure
    $receipt = Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json -AsHashtable -DateKind String
    switch ($mutation) {
      foreign { $receipt.resourceIds += '/subscriptions/11111111-1111-4111-8111-111111111111/resourceGroups/other/providers/Microsoft.Storage/storageAccounts/stforeign' }
      duplicate { $receipt.resourceIds += $resourceId }
      field { $receipt['accessToken'] = 'must-not-be-accepted' }
    }
    $receipt | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $receiptPath
    (Test-MaesterInfrastructureOwnership @parameters).SafeToDelete | Should -BeFalse
  }

  It 'rejects malformed receipt <Case> before reading ARM or changing the receipt' -ForEach @(
    @{ Case = 'string absence status'; Field = 'preexistenceStatus'; Value = '404' }
    @{ Case = 'string creation status'; Field = 'createStatus'; Value = '201' }
    @{ Case = 'culture-equivalent Ready state'; Field = 'state'; Value = "Re$([char]0x00AD)ady" }
    @{ Case = 'culture-equivalent lock state'; Field = 'lockStates'; Value = "Pres$([char]0x00AD)ent" }
  ) {
    Complete-TestInfrastructure -WithLocks
    $receipt = Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json -AsHashtable -DateKind String
    if ($Field -eq 'lockStates') { $receipt.lockStates[$lockId] = $Value }
    else { $receipt[$Field] = $Value }
    $receipt | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $receiptPath
    $before = Get-Content -LiteralPath $receiptPath -Raw
    $global:InfrastructureTestState.Requests.Clear()

    $result = Test-MaesterInfrastructureOwnership @parameters
    $result.SafeToDelete | Should -BeFalse
    $result.SafeToUnlock | Should -BeFalse
    $global:InfrastructureTestState.Requests.Count | Should -Be 0
    (Get-Content -LiteralPath $receiptPath -Raw) | Should -BeExactly $before
  }

  It 'rejects malformed live group <Case> before reading child inventories' -ForEach @(
    @{ Case = 'array resource ID' }
    @{ Case = 'array ownership marker' }
    @{ Case = 'array provisioning state' }
    @{ Case = 'culture-equivalent group ID' }
    @{ Case = 'culture-equivalent ownership marker' }
  ) {
    Complete-TestInfrastructure
    $state = $global:InfrastructureTestState
    $marker = $state.Group.tags['maester-ownership-id']
    switch ($Case) {
      'array resource ID' { $state.Group.id = @($groupId) }
      'array ownership marker' { $state.Group.tags['maester-ownership-id'] = @($marker) }
      'array provisioning state' { $state.Group.properties.provisioningState = @('Succeeded') }
      'culture-equivalent group ID' { $state.Group.id = $groupId.Replace('rg-fresh', "rg-fr$([char]0x00AD)esh") }
      'culture-equivalent ownership marker' { $state.Group.tags['maester-ownership-id'] = "$marker$([char]0x00AD)" }
    }
    $before = Get-Content -LiteralPath $receiptPath -Raw
    $state.Requests.Clear()

    $result = Test-MaesterInfrastructureOwnership @parameters
    $result.SafeToDelete | Should -BeFalse
    $result.SafeToUnlock | Should -BeFalse
    $state.Requests.Count | Should -Be 1
    $state.Requests[0].Method | Should -BeExactly 'GET'
    (Get-Content -LiteralPath $receiptPath -Raw) | Should -BeExactly $before
  }

  It 'rejects a raw array-wrapped receipt before any ARM reads' {
    Complete-TestInfrastructure
    $raw = '[' + (Get-Content -LiteralPath $receiptPath -Raw).Trim() + ']'
    [IO.File]::WriteAllText($receiptPath, $raw)
    $global:InfrastructureTestState.Requests.Clear()

    $result = Test-MaesterInfrastructureOwnership @parameters

    $result.SafeToDelete | Should -BeFalse
    $result.SafeToUnlock | Should -BeFalse
    $result.BlockingReason | Should -Match 'receipt.*JSON object'
    $global:InfrastructureTestState.Requests.Count | Should -Be 0
    [IO.File]::ReadAllText($receiptPath) | Should -BeExactly $raw
  }

  It 'rejects a Pending receipt paired with a claimed 201 create status' {
    $global:InfrastructureTestState.CreateThrow = $true
    { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw '*Synthetic timeout*'
    $receipt = Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json -AsHashtable -DateKind String
    $receipt.state | Should -BeExactly 'Pending'
    $receipt.createStatus = 201
    $receipt | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $receiptPath
    $before = Get-Content -LiteralPath $receiptPath -Raw
    $global:InfrastructureTestState.Requests.Clear()

    { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw '*ownership proof is malformed*'

    $global:InfrastructureTestState.Requests.Count | Should -Be 0
    (Get-Content -LiteralPath $receiptPath -Raw) | Should -BeExactly $before
  }

  It 'retains Pending when the create response uses array-valued ownership proof' {
    $global:InfrastructureTestState.ArrayCreateId = $true
    { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw '*did not return exact 201 Created proof*'
    $receipt = Get-Content -LiteralPath $receiptPath -Raw | ConvertFrom-Json -AsHashtable -DateKind String
    $receipt.state | Should -BeExactly 'Pending'
    $receipt.createStatus | Should -Be 0
  }

  It 'rejects target retargeting and unsafe environment paths before any ARM mutation' {
    $parameters.ResourceGroupName = 'other'
    { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw '*differs*'
    $parameters.EnvironmentName = '../other'
    { Initialize-MaesterInfrastructureOwnership @parameters } | Should -Throw '*safe*'
    Should -Invoke Invoke-MaesterInfrastructureArm -ModuleName Maester-InfrastructureOwnership -Times 0 -Exactly
  }

  It 'holds an exclusive lifecycle lock and rejects a symlink receipt' {
    Complete-TestInfrastructure
    $lock = [IO.FileStream]::new("$receiptPath.lock", [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
    try { (Test-MaesterInfrastructureOwnership @parameters).BlockingReason | Should -Match 'lifecycle lock' }
    finally { $lock.Dispose() }
    if (-not $IsWindows) {
      $target = Join-Path $root 'elsewhere.json'
      Move-Item -LiteralPath $receiptPath -Destination $target
      New-Item -ItemType SymbolicLink -Path $receiptPath -Target $target | Out-Null
      (Test-MaesterInfrastructureOwnership @parameters).BlockingReason | Should -Match 'symbolic links'
    }
  }
}

Describe 'Infrastructure ARM transport preserves exact HTTP outcomes' {
  BeforeEach {
    Mock Get-AzCliAccessToken -ModuleName Maester-InfrastructureOwnership { 'synthetic-not-a-real-token' }
    Mock Invoke-WebRequest -ModuleName Maester-InfrastructureOwnership { @{ StatusCode = 201; Headers = @{}; Content = '{"id":"exact"}' } }
  }
  It 'uses the exact ARM host, no redirects, and the actual status code without a create-only claim' {
    InModuleScope Maester-InfrastructureOwnership {
      $context = @{ binding = @{ resourceGroupId = '/subscriptions/11111111-1111-4111-8111-111111111111/resourceGroups/rg-test';
        subscriptionId = '11111111-1111-4111-8111-111111111111'; tenantId = '22222222-2222-4222-8222-222222222222' } }
      $result = Invoke-MaesterInfrastructureArm $context PUT "$($context.binding.resourceGroupId)?api-version=2021-04-01" @{ location = 'eastus2' }
      $result.StatusCode | Should -Be 201
      $result.Value.id | Should -BeExactly 'exact'
      Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
        $Method -eq 'PUT' -and $Uri -eq 'https://management.azure.com/subscriptions/11111111-1111-4111-8111-111111111111/resourceGroups/rg-test?api-version=2021-04-01' -and
        $MaximumRedirection -eq 0 -and $SkipHttpErrorCheck -and -not $Headers.ContainsKey('If-None-Match')
      }
    }
  }
  It 'checks the raw ARM response for <damage> without publishing partial inventory' -ForEach @(
    @{ damage = 'error'; read = 1; pending = $true }
    @{ damage = 'ranged absence'; read = 1; pending = $true }
    @{ damage = 'redirect'; read = 1; pending = $true }
    @{ damage = 'partial'; read = 1; pending = $true }
    @{ damage = 'duplicate'; read = 1; pending = $true }
    @{ damage = 'continuation'; read = 2 }
    @{ damage = 'range'; read = 2 }
    @{ damage = 'bad count'; read = 2 }
    @{ damage = 'capitalized count'; read = 2 }
    @{ damage = 'mixed-case count on locks'; read = 3 }
    @{ damage = 'noncanonical zero'; read = 2 }
    @{ damage = 'exact zero'; read = 4; complete = $true }
    @{ damage = 'absent count'; read = 4; complete = $true }
    @{ damage = 'row error'; read = 2 }
    @{ damage = 'null page'; read = 3 }
    @{ damage = 'empty page'; read = 3 }
    @{ damage = 'continuation'; read = 4 }
  ) {
    $binding = @{
      environmentName = 'fresh'; solutionName = 'function-app'
      tenantId = '22222222-2222-4222-8222-222222222222'; subscriptionId = '11111111-1111-4111-8111-111111111111'
    }
    $review = $binding.Clone()
    $binding.resourceGroupId = "/subscriptions/$($binding.subscriptionId)/resourceGroups/rg-fresh"
    $review.ResourceGroupName = 'rg-fresh'
    $review.OwnershipId = [guid]::NewGuid().ToString()
    $review.SourceHash = 'a' * 64
    $receipt = @{
      schemaVersion = 1; binding = $binding; state = 'Created'; createStatus = 201; preexistenceStatus = 404
      createdAt = [DateTimeOffset]::UtcNow.ToString('o'); ownershipId = $review.OwnershipId; sourceHash = $review.SourceHash
      resourceIds = @(); lockIds = @(); lockStates = @{}; externalSetupStarted = $false
    }
    if ($pending) { $receipt.state = 'Pending'; $receipt.createStatus = 0 }
    $review.Snapshot = [Text.Encoding]::UTF8.GetBytes(($receipt | ConvertTo-Json -Depth 5))
    $script:wire = @{
      reads = 0; failAt = $read; damage = $damage
      group = @{ id = $binding.resourceGroupId; tags = @{'maester-ownership-id' = $receipt.ownershipId}; properties = @{provisioningState = 'Succeeded'} }
    }
    Mock Get-AzCliSubscriptionContext -ModuleName Maester-InfrastructureOwnership {}
    Mock Invoke-WebRequest -ModuleName Maester-InfrastructureOwnership {
      $w = $script:wire
      $w.reads++
      $body = if ($Uri -match '/(resources|locks)\?') { @{value = @()} } else { $w.group }
      $reply = @{StatusCode = 200; Headers = @{}; Content = ($body | ConvertTo-Json -Compress -Depth 5)}
      if ($w.damage -eq 'exact zero' -and $w.reads -in 2, 3) { $reply.Content = '{"count":0,"value":[]}' }
      if ($w.reads -eq $w.failAt) {
        switch ($w.damage) {
          error { $reply.Content = '{"ERROR":null,' + $reply.Content.Substring(1) }
          'ranged absence' {
            $reply.StatusCode = 404
            $reply.Content = '{"error":{"code":"ResourceGroupNotFound"}}'
            $reply.Headers['Content-Range'] = 'bytes 0-2/9'
          }
          redirect { $reply.StatusCode = 302 }
          partial { $reply.StatusCode = 206 }
          duplicate { $reply.Content = '{"ID":"other",' + $reply.Content.Substring(1) }
          continuation { $reply.Headers['X-Ms-ContinuationToken'] = '' }
          range { $reply.Headers['content-range'] = $null }
          'bad count' { $reply.Content = '{"count":1,"value":[]}' }
          'capitalized count' { $reply.Content = '{"Count":1,"value":[]}' }
          'mixed-case count on locks' { $reply.Content = '{"CoUnT":1,"value":[]}' }
          'noncanonical zero' { $reply.Content = '{"Count":0,"value":[]}' }
          'row error' {
            $row = @{ id = "$($w.group.id)/providers/Microsoft.Storage/storageAccounts/stfresh"; error = $null }
            $reply.Content = @{ value = @($row) } | ConvertTo-Json -Depth 5
          }
          'null page' { $reply.Content = '{"value":[],"NEXTLINK":null}' }
          'empty page' { $reply.Content = '{"value":[],"nextLink":""}' }
        }
      }
      return $reply
    }
    $result = Get-MaesterRecoveryReview @review -ObserveArm -IncludeInterruptedInventory
    $result.Status | Should -BeExactly 'Blocked'
    if ($complete) {
      $result.ArmObservation | Should -BeExactly 'InterruptedInventoryObserved'
      $result.ObservedInventory.Classification | Should -BeExactly 'Unclassified'
      $result.ObservedInventory.ResourceIds.Count | Should -Be 0
      $result.ObservedInventory.LockIds.Count | Should -Be 0
    } else {
      $result.ArmObservation | Should -BeExactly 'Unresolved'
      $result.PSObject.Properties.Name | Should -Not -Contain 'ObservedInventory'
    }
    $result.PSObject.Properties.Name | Should -Not -Contain 'ArmMarker'
    $wire.reads | Should -Be $read
    Should -Invoke Invoke-WebRequest -ModuleName Maester-InfrastructureOwnership -Times 0 -Exactly -ParameterFilter { $Method -ne 'GET' }
  }


  It 'requires complete raw HTTP 201 proof for <case>' -ForEach @(
    @{ case = 'exact' }, @{ case = 'array' }, @{ case = 'invalid JSON' }, @{ case = 'error' }
    @{ case = 'range' }, @{ case = 'continuation' }, @{ case = 'failed state' }, @{ case = 'page' }
    @{ case = 'capitalized properties' }, @{ case = 'mixed-case properties' }, @{ case = 'capitalized state' }
    @{ case = 'noncanonical success' }, @{ case = 'exact success' }
  ) {
    $project = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
    New-Item (Join-Path $project 'infra') -ItemType Directory -Force | Out-Null
    Set-Content (Join-Path $project 'infra/main.bicep') "targetScope = 'resourceGroup'"
    $script:rawReceiptPath = Join-Path $project '.azure/fresh/maester-infrastructure-ownership.json'
    $script:rawCreateContext = @{
      root = $project
      resourceGroupName = 'rg-fresh'
      values = @{ AZURE_LOCATION = 'eastus2' }
      binding = [ordered]@{
        environmentName = 'fresh'; solutionName = 'function-app'
        tenantId = '22222222-2222-4222-8222-222222222222'
        subscriptionId = '11111111-1111-4111-8111-111111111111'
        resourceGroupId = '/subscriptions/11111111-1111-4111-8111-111111111111/resourceGroups/rg-fresh'
      }
    }
    $script:createCase = $case
    Mock Resolve-MaesterInfrastructureContext -ModuleName Maester-InfrastructureOwnership { $script:rawCreateContext }
    Mock Set-MaesterInfrastructureResourceGroup -ModuleName Maester-InfrastructureOwnership {}
    Mock Invoke-WebRequest -ModuleName Maester-InfrastructureOwnership -ParameterFilter { $Method -eq 'GET' } {
      @{ StatusCode = 404; Headers = @{}; Content = '{"error":{"code":"ResourceGroupNotFound"}}' }
    }
    Mock Invoke-WebRequest -ModuleName Maester-InfrastructureOwnership -ParameterFilter { $Method -eq 'PUT' } {
      $pending = Get-Content -LiteralPath $script:rawReceiptPath -Raw | ConvertFrom-Json -AsHashtable -DateKind String
      if ($pending.state -cne 'Pending' -or $pending.createStatus -ne 0) { throw 'Expected durable Pending checkpoint.' }
      $request = $Body | ConvertFrom-Json -AsHashtable
      $content = @{ id = $script:rawCreateContext.binding.resourceGroupId; tags = $request.tags } | ConvertTo-Json -Compress
      $reply = @{ StatusCode = 201; Headers = @{}; Content = $content }
      switch ($script:createCase) {
        array { $reply.Content = '[' + $content + ']' }
        'invalid JSON' { $reply.Content = '{' }
        error { $reply.Content = '{"error":null,' + $content.Substring(1) }
        range { $reply.Headers['Content-Range'] = 'bytes 0-4/9' }
        continuation { $reply.Headers['x-ms-continuationtoken'] = 'next' }
        'failed state' { $reply.Content = '{"properties":{"provisioningState":"Failed"},' + $content.Substring(1) }
        'capitalized properties' { $reply.Content = '{"Properties":{"provisioningState":"Failed"},' + $content.Substring(1) }
        'mixed-case properties' { $reply.Content = '{"pRoPeRtIeS":{"provisioningState":"Failed"},' + $content.Substring(1) }
        'capitalized state' { $reply.Content = '{"properties":{"ProvisioningState":"Failed"},' + $content.Substring(1) }
        'noncanonical success' { $reply.Content = '{"Properties":{"provisioningState":"Succeeded"},' + $content.Substring(1) }
        'exact success' { $reply.Content = '{"properties":{"provisioningState":"Succeeded"},' + $content.Substring(1) }
        page { $reply.Content = '{"nextLink":null,' + $content.Substring(1) }
      }
      $reply
    }

    $blocked = $case -notin 'exact', 'exact success'
    if ($blocked) {
      $message = switch ($case) {
        { $_ -in 'array', 'invalid JSON' } { '*ARM infrastructure response is malformed*' }
        { $_ -in 'range', 'continuation' } { '*partial or paginated*' }
        default { '*contradictory*' }
      }
      { Initialize-MaesterInfrastructureOwnership -ProjectRoot $project -EnvironmentName fresh -SolutionName function-app } |
        Should -Throw $message
      "$rawReceiptPath.create-observation" | Should -Not -Exist
    } else {
      (Initialize-MaesterInfrastructureOwnership -ProjectRoot $project -EnvironmentName fresh -SolutionName function-app).Owned | Should -BeTrue
    }

    $receipt = Get-Content -LiteralPath $script:rawReceiptPath -Raw | ConvertFrom-Json -AsHashtable -DateKind String
    $receipt.state | Should -BeExactly $(if ($blocked) { 'Pending' } else { 'Created' })
    $receipt.createStatus | Should -Be $(if ($blocked) { 0 } else { 201 })
    Should -Invoke Invoke-WebRequest -ModuleName Maester-InfrastructureOwnership -Times 1 -Exactly -ParameterFilter { $Method -eq 'PUT' }
  }

  It 'rejects duplicate ARM error members before terminal proof: <case>' -ForEach @(
    @{ case = 'duplicate root error'; body = '{"error":{"code":"AuthorizationFailed"},"error":{"code":"LockNotFound"}}' }
    @{ case = 'duplicate nested code'; body = '{"error":{"code":"AuthorizationFailed","code":"LockNotFound"}}' }
    @{ case = 'escaped duplicate nested code'; body = '{"error":{"code":"AuthorizationFailed","c\u006fde":"LockNotFound"}}' }
  ) {
    $script:terminalWireResponse = $body
    Mock Get-AzCliSubscriptionContext -ModuleName Maester-InfrastructureOwnership {}
    Mock Invoke-WebRequest -ModuleName Maester-InfrastructureOwnership { @{ StatusCode = 404; Headers = @{}; Content = $script:terminalWireResponse } }
    InModuleScope Maester-InfrastructureOwnership {
      $context = @{ binding = @{ resourceGroupId = '/subscriptions/11111111-1111-4111-8111-111111111111/resourceGroups/rg-test';
        subscriptionId = '11111111-1111-4111-8111-111111111111'; tenantId = '22222222-2222-4222-8222-222222222222' } }
      $target = @{ Path = "$($context.binding.resourceGroupId)/providers/Microsoft.Authorization/locks/exact?api-version=2016-09-01"; NotFound = 'LockNotFound' }
      { Assert-MaesterTerminalArmAbsence $context @($target) } | Should -Throw '*ARM infrastructure response is malformed*'
    }
    Should -Invoke Invoke-WebRequest -ModuleName Maester-InfrastructureOwnership -Times 1 -Exactly -ParameterFilter { $Method -eq 'GET' }
    Should -Invoke Invoke-WebRequest -ModuleName Maester-InfrastructureOwnership -Times 0 -Exactly -ParameterFilter { $Method -ne 'GET' }
  }

  It 'rejects malformed JSON, transport uncertainty, or missing token without exposing credentials' -ForEach @(
    @{ failure = 'json' }, @{ failure = 'transport' }, @{ failure = 'token' }
  ) {
    if ($failure -eq 'json') { Mock Invoke-WebRequest -ModuleName Maester-InfrastructureOwnership { @{ StatusCode = 201; Headers = @{}; Content = 'not-json' } } }
    if ($failure -eq 'transport') { Mock Invoke-WebRequest -ModuleName Maester-InfrastructureOwnership { throw 'remote failure synthetic-not-a-real-token' } }
    if ($failure -eq 'token') { Mock Get-AzCliAccessToken -ModuleName Maester-InfrastructureOwnership { $null } }
    InModuleScope Maester-InfrastructureOwnership {
      $context = @{ binding = @{ resourceGroupId = '/subscriptions/11111111-1111-4111-8111-111111111111/resourceGroups/rg-test';
        subscriptionId = '11111111-1111-4111-8111-111111111111'; tenantId = '22222222-2222-4222-8222-222222222222' } }
      try { Invoke-MaesterInfrastructureArm $context PUT "$($context.binding.resourceGroupId)?api-version=2021-04-01" @{ location = 'eastus2' }; throw 'Expected transport rejection.' }
      catch { $_.Exception.Message | Should -Not -Match 'synthetic-not-a-real-token'; $_.Exception.Message | Should -Not -Be 'Expected transport rejection.' }
    }
    if ($failure -eq 'token') { Should -Invoke Invoke-WebRequest -ModuleName Maester-InfrastructureOwnership -Times 0 -Exactly }
  }
}

Describe 'Infrastructure selected-environment working directory' {
  It 'pins both azd read and write to ProjectRoot and restores the calling directory' {
    $root = Join-Path $TestDrive 'project with spaces'
    New-Item -ItemType Directory -Path $root -Force | Out-Null
    InModuleScope Maester-InfrastructureOwnership -Parameters @{ ProjectRoot = $root } {
      param($ProjectRoot)
      $before = (Get-Location).Path
      $global:InfrastructureSeenLocations = [Collections.Generic.List[string]]::new()
      function azd {
        $global:InfrastructureSeenLocations.Add((Get-Location).Path)
        $global:LASTEXITCODE = 0
        if ($args[1] -eq 'get-values') { '{"AZURE_ENV_NAME":"fresh"}' }
      }
      try {
        (Get-MaesterInfrastructureEnvironment 'fresh' $ProjectRoot).AZURE_ENV_NAME | Should -BeExactly 'fresh'
        Set-MaesterInfrastructureResourceGroup 'fresh' 'rg-fresh' $ProjectRoot
        $global:InfrastructureSeenLocations.ToArray() | Should -Be @($ProjectRoot, $ProjectRoot)
        (Get-Location).Path | Should -BeExactly $before
      } finally { Remove-Variable InfrastructureSeenLocations -Scope Global -ErrorAction SilentlyContinue }
    }
  }
}

Describe 'Infrastructure ownership Ordinal azd environment identity' {
  BeforeEach {
    $script:ordRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
    New-Item (Join-Path $ordRoot 'infra') -ItemType Directory -Force | Out-Null
    Set-Content (Join-Path $ordRoot 'infra/main.bicep') "targetScope = 'resourceGroup'"
    $script:ordSub = '11111111-1111-4111-8111-111111111111'
    $script:ordTenant = '22222222-2222-4222-8222-222222222222'
    $script:ordEnv = 'lab'
    $script:ordGroup = 'rg-lab'
    $script:ordGroupId = "/subscriptions/$ordSub/resourceGroups/$ordGroup"
    $script:ordResourceId = "$ordGroupId/providers/Microsoft.Storage/storageAccounts/stlab"
    $script:ordReceiptPath = Join-Path $ordRoot ".azure/$ordEnv/maester-infrastructure-ownership.json"
    $script:ordParams = @{
      ProjectRoot       = $ordRoot
      EnvironmentName   = $ordEnv
      SolutionName      = 'container-app-job'
      SubscriptionId    = $ordSub
      TenantId          = $ordTenant
      ResourceGroupName = $ordGroup
    }

    $script:savedOrdEnv = @{}
    foreach ($name in @('AZURE_ENV_NAME', 'AZURE_TENANT_ID', 'AZURE_SUBSCRIPTION_ID', 'AZURE_RESOURCE_GROUP', 'AZURE_LOCATION')) {
      $savedOrdEnv[$name] = [Environment]::GetEnvironmentVariable($name)
      [Environment]::SetEnvironmentVariable($name, $null)
    }
    $script:savedOrdAzd = (Get-Command azd -CommandType Function -ErrorAction SilentlyContinue).ScriptBlock

    $global:OrdinalOwnershipState = @{
      NamedEnv = $ordEnv
      Sub      = $ordSub
      Tenant   = $ordTenant
      Group    = $ordGroup
      Location = 'eastus2'
      ArmCalls = 0
    }
    function global:azd {
      $a = @($args); $s = $global:OrdinalOwnershipState; $global:LASTEXITCODE = 0
      if ($a[0] -eq 'env' -and $a[1] -eq 'get-values') {
        return (@{
          AZURE_ENV_NAME        = $s.NamedEnv
          AZURE_SUBSCRIPTION_ID = $s.Sub
          AZURE_TENANT_ID       = $s.Tenant
          AZURE_RESOURCE_GROUP  = $s.Group
          AZURE_LOCATION        = $s.Location
        } | ConvertTo-Json -Compress)
      }
      if ($a[0] -eq 'env' -and $a[1] -eq 'set') { return }
      throw "Unexpected azd command: $($a -join ' ')"
    }

    Mock Get-AzCliSubscriptionContext -ModuleName Maester-InfrastructureOwnership {}
    Mock Invoke-MaesterInfrastructureArm -ModuleName Maester-InfrastructureOwnership {
      $global:OrdinalOwnershipState.ArmCalls++
      return @{ StatusCode = 404; Value = $null }
    }

    function New-ReadyReceiptFile {
      param(
        [AllowNull()][object]$BindingEnvironmentName = $ordEnv,
        [AllowNull()][object]$BindingResourceGroupId = $ordGroupId
      )
      [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($ordReceiptPath)) | Out-Null
      $sourceHash = InModuleScope Maester-InfrastructureOwnership -Parameters @{ Root = $ordRoot } {
        param($Root)
        Get-MaesterInfrastructureSourceHash $Root
      }
      $receipt = [ordered]@{
        schemaVersion        = 1
        binding              = [ordered]@{
          environmentName = $BindingEnvironmentName
          solutionName    = 'container-app-job'
          tenantId        = $ordTenant
          subscriptionId  = $ordSub
          resourceGroupId = $BindingResourceGroupId
        }
        state                = 'Ready'
        ownershipId          = '33333333-3333-4333-8333-333333333333'
        sourceHash           = $sourceHash
        preexistenceStatus   = 404
        createStatus         = 201
        createdAt            = '2026-12-07T00:00:00.0000000+00:00'
        resourceIds          = @($ordResourceId)
        lockIds              = @()
        lockStates           = @{}
        externalSetupStarted = $false
      }
      [IO.File]::WriteAllText($ordReceiptPath, ($receipt | ConvertTo-Json -Depth 12))
    }
  }

  AfterEach {
    foreach ($name in $savedOrdEnv.Keys) { [Environment]::SetEnvironmentVariable($name, $savedOrdEnv[$name]) }
    Remove-Item function:global:azd -ErrorAction SilentlyContinue
    if ($savedOrdAzd) { Set-Item function:global:azd $savedOrdAzd }
    Remove-Variable OrdinalOwnershipState -Scope Global -ErrorAction SilentlyContinue
  }

  It 'rejects <Case> named azd environment before receipt write or ARM calls in Initialize-MaesterInfrastructureOwnership and Register-MaesterExternalSetupStarted' -ForEach @(
    @{ Case = 'soft-hyphen'; ReturnedEnv = "l$([char]0x00AD)ab" }
    @{ Case = 'case-mismatch'; ReturnedEnv = 'Lab' }
    @{ Case = 'one-element-array'; ReturnedEnv = @('lab') }
    @{ Case = 'object'; ReturnedEnv = @{ value = 'lab' } }
    @{ Case = 'null'; ReturnedEnv = $null }
  ) {
    $global:OrdinalOwnershipState.NamedEnv = $ReturnedEnv
    { Initialize-MaesterInfrastructureOwnership @ordParams } | Should -Throw '*selected azd environment identity does not match*'
    Test-Path -LiteralPath $ordReceiptPath | Should -BeFalse
    $global:OrdinalOwnershipState.ArmCalls | Should -Be 0

    New-ReadyReceiptFile
    $beforeHash = (Get-FileHash -LiteralPath $ordReceiptPath -Algorithm SHA256).Hash
    { Register-MaesterExternalSetupStarted @ordParams } | Should -Throw '*selected azd environment identity does not match*'
    (Get-FileHash -LiteralPath $ordReceiptPath -Algorithm SHA256).Hash | Should -BeExactly $beforeHash
    (Get-Content -LiteralPath $ordReceiptPath -Raw | ConvertFrom-Json).externalSetupStarted | Should -BeFalse
    $global:OrdinalOwnershipState.ArmCalls | Should -Be 0
  }

  It 'rejects <Case> ambient AZURE_ENV_NAME before receipt write in Initialize-MaesterInfrastructureOwnership and Register-MaesterExternalSetupStarted' -ForEach @(
    @{ Case = 'soft-hyphen'; AmbientEnv = "l$([char]0x00AD)ab" }
    @{ Case = 'case-mismatch'; AmbientEnv = 'Lab' }
  ) {
    [Environment]::SetEnvironmentVariable('AZURE_ENV_NAME', $AmbientEnv)
    { Initialize-MaesterInfrastructureOwnership @ordParams } | Should -Throw '*process AZURE_ENV_NAME differs*'
    Test-Path -LiteralPath $ordReceiptPath | Should -BeFalse
    $global:OrdinalOwnershipState.ArmCalls | Should -Be 0

    New-ReadyReceiptFile
    $beforeHash = (Get-FileHash -LiteralPath $ordReceiptPath -Algorithm SHA256).Hash
    { Register-MaesterExternalSetupStarted @ordParams } | Should -Throw '*process AZURE_ENV_NAME differs*'
    (Get-FileHash -LiteralPath $ordReceiptPath -Algorithm SHA256).Hash | Should -BeExactly $beforeHash
    (Get-Content -LiteralPath $ordReceiptPath -Raw | ConvertFrom-Json).externalSetupStarted | Should -BeFalse
  }

  It 'rejects <Case> receipt binding before receipt write in Initialize-MaesterInfrastructureOwnership and Register-MaesterExternalSetupStarted' -ForEach @(
    @{ Case = 'soft-hyphen environmentName'; ReceiptEnv = "l$([char]0x00AD)ab"; ArrayGroupId = $false }
    @{ Case = 'case-mismatch environmentName'; ReceiptEnv = 'Lab'; ArrayGroupId = $false }
    @{ Case = 'one-element-array environmentName'; ReceiptEnv = @('lab'); ArrayGroupId = $false }
    @{ Case = 'object environmentName'; ReceiptEnv = @{ value = 'lab' }; ArrayGroupId = $false }
    @{ Case = 'null environmentName'; ReceiptEnv = $null; ArrayGroupId = $false }
    @{ Case = 'one-element-array resourceGroupId'; ReceiptEnv = 'lab'; ArrayGroupId = $true }
  ) {
    if ($ArrayGroupId) {
      New-ReadyReceiptFile -BindingEnvironmentName $ReceiptEnv -BindingResourceGroupId (,@($ordGroupId))
      (Get-Content -LiteralPath $ordReceiptPath -Raw) | Should -Match '"resourceGroupId"\s*:\s*\['
    }
    else {
      New-ReadyReceiptFile -BindingEnvironmentName $ReceiptEnv
    }
    $beforeHash = (Get-FileHash -LiteralPath $ordReceiptPath -Algorithm SHA256).Hash

    { Initialize-MaesterInfrastructureOwnership @ordParams } | Should -Throw '*receipt target binding differs*'
    (Get-FileHash -LiteralPath $ordReceiptPath -Algorithm SHA256).Hash | Should -BeExactly $beforeHash
    $global:OrdinalOwnershipState.ArmCalls | Should -Be 0

    { Register-MaesterExternalSetupStarted @ordParams } | Should -Throw '*receipt target binding differs*'
    (Get-FileHash -LiteralPath $ordReceiptPath -Algorithm SHA256).Hash | Should -BeExactly $beforeHash
    (Get-Content -LiteralPath $ordReceiptPath -Raw | ConvertFrom-Json).externalSetupStarted | Should -BeFalse
    $global:OrdinalOwnershipState.ArmCalls | Should -Be 0
  }

  It 'preserves case-insensitive ARM resourceGroupId matching when environmentName matches ordinally' {
    $mixedGroupId = "/SUBSCRIPTIONS/$($ordSub.ToUpperInvariant())/RESOURCEGROUPS/$($ordGroup.ToUpperInvariant())"
    New-ReadyReceiptFile -BindingEnvironmentName $ordEnv -BindingResourceGroupId $mixedGroupId
    Mock Invoke-MaesterInfrastructureArm -ModuleName Maester-InfrastructureOwnership {
      return @{
        StatusCode = 200
        Value      = @{
          id         = "/SUBSCRIPTIONS/$($global:OrdinalOwnershipState.Sub.ToUpperInvariant())/RESOURCEGROUPS/$($global:OrdinalOwnershipState.Group.ToUpperInvariant())"
          tags       = @{ 'maester-ownership-id' = '33333333-3333-4333-8333-333333333333' }
          properties = @{ provisioningState = 'Succeeded' }
        }
      }
    }

    $init = Initialize-MaesterInfrastructureOwnership @ordParams
    $init.Owned | Should -BeTrue
    $init.State | Should -BeExactly 'Ready'

    $reg = Register-MaesterExternalSetupStarted @ordParams
    $reg.ExternalSetupStarted | Should -BeTrue
    (Get-Content -LiteralPath $ordReceiptPath -Raw | ConvertFrom-Json).externalSetupStarted | Should -BeTrue
  }
}
