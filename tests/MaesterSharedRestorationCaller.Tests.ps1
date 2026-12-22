BeforeAll {
  $hooks = Join-Path (Split-Path $PSScriptRoot -Parent) 'components/powershell/maester-azd-hooks'
  Import-Module (Join-Path $hooks 'Maester-OwnershipJournal.psm1') -Force
  Import-Module (Join-Path $hooks 'Maester-PreDownCleanup.psm1') -Force
  Import-Module (Join-Path $PSScriptRoot '../tooling/Maester-SharedRestorationCheckpoint.psm1') -Force

  function Get-CallerJournalDigest {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $project -Binding $binding -RequireExisting
    try {
      (Get-MaesterOwnershipJournal -Session $session -IncludeSnapshotDigest).SnapshotSha256
    } finally {
      $session.Dispose()
    }
  }
}

AfterAll {
  Remove-Module Maester-PreDownCleanup,Maester-OwnershipJournal,Maester-SharedRestorationCheckpoint -ErrorAction SilentlyContinue
}

Describe 'Shared restoration evidence at the real cleanup caller boundary' {
  BeforeEach {
    $binding = @{
      environmentName='shared-caller';solutionName='function-app'
      tenantId='11111111-1111-4111-8111-111111111111'
      subscriptionId='22222222-2222-4222-8222-222222222222'
      setupClientId='33333333-3333-4333-8333-333333333333'
      resourceGroupId='/subscriptions/22222222-2222-4222-8222-222222222222/resourceGroups/shared-caller'
    }
    $project = Join-Path $TestDrive ([guid]::NewGuid().ToString())
    $null = New-Item -ItemType Directory -Path $project
    $directory = Join-Path $project 'restoration-checkpoints'
    $null = New-Item -ItemType Directory -Path $directory
    $siteId = "$($binding.resourceGroupId)/providers/Microsoft.Web/sites/adopted-fixture"

    # All reachable provider boundaries return fixtures or throw.
    Mock Get-AzCliSubscriptionContext -ModuleName Maester-PreDownCleanup { @{id=$SubscriptionId;tenantId=$TenantId;state='Enabled'} }
    Mock Invoke-MaesterCleanupArmRequest -ModuleName Maester-PreDownCleanup {
      if ($Method -ne 'GET') { throw 'Unexpected ARM write in caller test.' }
      if ($ResourceId -ceq $Binding.resourceGroupId) { return @{StatusCode=404;RawBody='{"error":{"code":"ResourceGroupNotFound"}}'} }
      if ($ResourceId -ceq "$($Binding.resourceGroupId)/providers/Microsoft.Web/sites/adopted-fixture") {
        return @{StatusCode=200;Value=@{id=$ResourceId}}
      }
      throw 'Unexpected ARM read in caller test.'
    }
    Mock Initialize-MaesterCleanupGraph -ModuleName Maester-PreDownCleanup { @{clientIds=@();objectIds=@()} }
    Mock Initialize-MaesterCleanupExchange -ModuleName Maester-PreDownCleanup {}
    Mock Invoke-MaesterCleanupGraphRequest -ModuleName Maester-PreDownCleanup { throw 'Unexpected Graph transport in caller test.' }
    Mock Invoke-MaesterCleanupAdoRequest -ModuleName Maester-PreDownCleanup { throw 'Unexpected ADO transport in caller test.' }
    Mock Invoke-MaesterCleanupDelete -ModuleName Maester-PreDownCleanup { throw 'Unexpected deletion in caller test.' }
    Mock Confirm-MaesterCleanupPlan -ModuleName Maester-PreDownCleanup { throw 'Unexpected approval prompt in caller test.' }
  }

  It 'preserves a reused <Kind> through simulated <Observation> and cleanup retries' -ForEach @(
    @{Kind='OAuth2PermissionGrant';Observation='unknown';CheckpointState='readbackUnknown';Blocker='*shared mutation*cannot be restored safely*'}
    @{Kind='OAuth2PermissionGrant';Observation='before';CheckpointState='beforeObservedNotRestoreProof';Blocker='*shared mutation*cannot be restored safely*'}
    @{Kind='WebAppAuthConfiguration';Observation='after';CheckpointState='afterObservedNewReviewRequired';Blocker='*Web App still exists*cannot be discharged*'}
    @{Kind='WebAppAuthConfiguration';Observation='drift';CheckpointState='concurrentChangeConflict';Blocker='*Web App still exists*cannot be discharged*'}
  ) {
    $session = Open-MaesterOwnershipJournal -ProjectRoot $project -Binding $binding
    try {
      if ($Kind -ceq 'OAuth2PermissionGrant') {
        $expected = @{clientId='44444444-4444-4444-8444-444444444444';resourceId='55555555-5555-4555-8555-555555555555';consentType='AllPrincipals'}
        $ids = @{grantId='adopted-fixture-grant'}
        $before = @{scopes=@('User.Read')}
        $after = @{scopes=@('User.Read','Group.Read.All')}
      } else {
        $expected = @{webAppResourceId=$siteId;appId='66666666-6666-4666-8666-666666666666'}
        $ids = @{webAppResourceId=$siteId}
        $before = @{excludedPaths=@('/fixture-before')}
        $after = @{excludedPaths=@('/fixture-after')}
      }
      $record = Start-MaesterOwnedOperation -Session $session -Key 'restoration/shared' -Kind $Kind -PlanHash ('c'*64) -Ownership Mutation -Expected $expected -Before $before -After $after
      $null = Complete-MaesterOwnedOperation -Session $session -OperationId $record.operationId -ExactIds $ids
    } finally {
      $session.Dispose()
    }
    $originalDigest = Get-CallerJournalDigest
    $now = [DateTimeOffset]::Parse('2026-12-21T10:00:00+00:00')
    $checkpointBinding = @{
      operationId=$record.operationId;targetHash=('a'*64);journalHash=$originalDigest
      planHash=('c'*64);approvalHash=('d'*64);beforeHash=('e'*64);afterHash=('f'*64);versionHash=('0'*64)
      approvalExpiresUtc=$now.AddMinutes(5).ToString('o')
    }
    $checkpointArgs = @{Directory=$directory;Binding=$checkpointBinding;Now=$now}
    $null = Update-MaesterSharedRestorationCheckpoint -Initialize @checkpointArgs
    $checkpointArgs.Now = $now.AddMinutes(6)
    $provider = switch ($Observation) {
      unknown { @{ObservedState='unknown'} }
      before { @{ObservedState='present';CurrentHash=$checkpointBinding.beforeHash} }
      after { @{ObservedState='present';CurrentHash=$checkpointBinding.afterHash} }
      drift { @{ObservedState='present';CurrentHash=('1'*64)} }
    }
    $result = Update-MaesterSharedRestorationCheckpoint @provider @checkpointArgs
    $result.state | Should -BeExactly $CheckpointState
    $result.retryAllowed | Should -BeFalse

    { Get-MaesterOwnedCleanupPlan -ProjectRoot $project -Binding $binding } | Should -Throw $Blocker
    { Invoke-MaesterOwnedCleanupPostDown -ProjectRoot $project -Binding $binding -ApprovedPlanHash $checkpointBinding.planHash } |
      Should -Throw $Blocker

    (Get-CallerJournalDigest) | Should -BeExactly $originalDigest
    @(Get-Content -LiteralPath (Join-Path $directory "$($checkpointBinding.targetHash).jsonl")).Count | Should -Be 2
    Should -Invoke Invoke-MaesterCleanupDelete -ModuleName Maester-PreDownCleanup -Times 0 -Exactly
    Should -Invoke Invoke-MaesterCleanupGraphRequest -ModuleName Maester-PreDownCleanup -Times 0 -Exactly
    Should -Invoke Invoke-MaesterCleanupAdoRequest -ModuleName Maester-PreDownCleanup -Times 0 -Exactly
    Should -Invoke Confirm-MaesterCleanupPlan -ModuleName Maester-PreDownCleanup -Times 0 -Exactly
    if ($Kind -ceq 'OAuth2PermissionGrant') {
      Should -Invoke Get-AzCliSubscriptionContext -ModuleName Maester-PreDownCleanup -Times 0 -Exactly
      Should -Invoke Initialize-MaesterCleanupGraph -ModuleName Maester-PreDownCleanup -Times 0 -Exactly
    }
  }
}
