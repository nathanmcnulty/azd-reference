BeforeAll {
  $hooks = Join-Path $PSScriptRoot '../components/powershell/maester-azd-hooks'
  Import-Module "$hooks/Maester-OwnershipJournal.psm1" -Force
  $infra = Import-Module "$hooks/Maester-InfrastructureOwnership.psm1" -PassThru
  function Assert-Busy($Path) {
    { $stream = [IO.File]::Open("$Path.lock",'OpenOrCreate','ReadWrite','None'); $stream.Dispose() } | Should -Throw
  }
}

Describe 'First-generation Automation receipt under both lifecycle locks' {
  BeforeEach {
    $root = Join-Path $TestDrive ([guid]::NewGuid().ToString())
    $dir = Join-Path $root '.azure/fresh'
    $null = [IO.Directory]::CreateDirectory($dir)
    $null = [IO.Directory]::CreateDirectory("$root/infra")
    Set-Content "$root/infra/main.bicep" '// offline'
    $receipt = "$dir/maester-infrastructure-ownership.json"
    $journal = "$dir/maester-setup-ownership.json"
    $group = '/subscriptions/11111111-1111-4111-8111-111111111111/resourceGroups/demo-explicit'
    $account = "$group/providers/Microsoft.Automation/automationAccounts/aa-fresh"
    $lockId = "$account/providers/Microsoft.Authorization/locks/lock-cannot-delete-automation"
    $marker = '55555555-5555-4555-8555-555555555555'
    $target = @{
      environmentName='fresh'; tenantId='22222222-2222-4222-8222-222222222222'; subscriptionId=$group.Split('/')[2]
      solutionName='automation-account'; resourceGroupId=$group
    }
    $proof = [ordered]@{
      schemaVersion=1; binding=$target; state='Ready'; ownershipId=$marker
      sourceHash=(& $infra { param($Root) Get-MaesterInfrastructureSourceHash $Root } $root)
      preexistenceStatus=404; createStatus=201; createdAt=[DateTimeOffset]::UtcNow.ToString('o')
      resourceIds=@($account,$lockId); lockIds=@($lockId); lockStates=@{$lockId='Present'}; externalSetupStarted=$false
    }
    [IO.File]::WriteAllText($receipt, ($proof|ConvertTo-Json -Compress))
    $binding = $target + @{
      setupClientId='33333333-3333-4333-8333-333333333333'; runtimeResourceId=$account
      runtimePrincipalId='44444444-4444-4444-8444-444444444444'
      automationFirstGenerationId=$marker; automationReceiptSha256=(Get-FileHash $receipt).Hash.ToLowerInvariant()
      automationGrantPlanHash='a'*64
    }
    $open = @{ProjectRoot=$root; Binding=$binding; LockTimeoutMilliseconds=0; StartAutomationSetup=$true}
    $session=$null
  }
  AfterEach { if ($session) { $session.Dispose() } }

  It 'registers only its approved receipt, holds both locks, and refuses restart' {
    $session=Open-MaesterOwnershipJournal @open
    Assert-Busy $receipt
    Assert-Busy $journal
    $j=Get-MaesterOwnershipJournal $session
    $j.binding.automationFirstGenerationId | Should -BeExactly $marker
    $j.binding.automationReceiptSha256 | Should -BeExactly $binding.automationReceiptSha256
    $j.binding.Contains('infrastructureOwnershipId') | Should -BeFalse
    (Get-Content $receipt -Raw|ConvertFrom-Json).externalSetupStarted | Should -BeTrue
    $session.Dispose()
    { Open-MaesterOwnershipJournal @open } | Should -Throw '*Existing Automation journal*'
    foreach ($file in $journal,$receipt) { [IO.File]::Open("$file.lock",'Open','ReadWrite','None').Dispose() }
  }
  It 'leaves the reviewed receipt untouched when the <held> lock is held' -ForEach @(@{held='receipt'},@{held='journal'}) {
    $file=if ($held -eq 'journal') { $journal } else { $receipt }
    $busy=[IO.File]::Open("$file.lock",'OpenOrCreate','ReadWrite','None')
    try { { Open-MaesterOwnershipJournal @open } | Should -Throw '*lock*' } finally { $busy.Dispose() }
    (Get-FileHash $receipt).Hash.ToLowerInvariant() | Should -BeExactly $binding.automationReceiptSha256
    $journal | Should -Not -Exist
    [IO.File]::Open("$receipt.lock",'OpenOrCreate','ReadWrite','None').Dispose()
  }
  It 'refuses <_> without starting setup' -ForEach @(
    'ordinary','switched','Function','wrong account','child','wrong ID','blank hash','source','changed bytes','terminal','used','removed lock'
  ) {
    $fault=$_
    switch ($fault) {
      'ordinary' { $open.StartAutomationSetup=$false }
      'switched' { $binding.infrastructureOwnershipId=$marker }
      'Function' { $binding.functionFirstGenerationId=$marker }
      'wrong account' { $binding.runtimeResourceId="$account-other" }
      'child' { $binding.runtimeResourceId="$account/runbooks/other" }
      'wrong ID' { $binding.automationFirstGenerationId=$binding.tenantId }
      'blank hash' { $binding.automationReceiptSha256='' }
      'source' { Add-Content "$root/infra/main.bicep" '// drift' }
      'changed bytes' { [IO.File]::AppendAllText($receipt, ' ') }
      'terminal' { Set-Content "$receipt.terminal" 'stop' }
      'used' { $proof.externalSetupStarted=$true }
      'removed lock' { $proof.lockStates[$lockId]='Removed' }
    }
    if ($fault -in 'used','removed lock') {
      if ($fault -eq 'used') { $proof.externalSetupStarted | Should -BeTrue }
      else { $proof.lockStates[$lockId] | Should -BeExactly 'Removed' }
      [IO.File]::WriteAllText($receipt, ($proof|ConvertTo-Json -Compress))
      $binding.automationReceiptSha256=(Get-FileHash $receipt).Hash.ToLowerInvariant()
    }
    $before=(Get-FileHash $receipt).Hash
    { Open-MaesterOwnershipJournal @open } | Should -Throw
    (Get-FileHash $receipt).Hash | Should -BeExactly $before
    $journal | Should -Not -Exist
  }
  It 'checks again after journal creation and before registering external setup' {
    Mock Read-MaesterJournalFile -ModuleName Maester-OwnershipJournal {
      $path=Join-Path (Split-Path $Session.JournalPath) 'maester-infrastructure-ownership.json'
      [IO.File]::AppendAllText($path,' ')
      Get-Content $Session.JournalPath -Raw | ConvertFrom-Json -AsHashtable
    }
    { Open-MaesterOwnershipJournal @open } | Should -Throw '*receipt changed*'
    (Get-Content $receipt -Raw|ConvertFrom-Json).externalSetupStarted | Should -BeFalse
    $journal | Should -Exist
  }
  It 'blocks a new pending operation on started receipt drift' {
    $session=Open-MaesterOwnershipJournal @open
    [IO.File]::AppendAllText($receipt,' ')
    { Start-MaesterOwnedOperation -Session $session -PlanHash ('a'*64) -Kind GraphAppRoleAssignment -Key 'graph-role:test' -Ownership Created -Expected @{} } |
      Should -Throw '*receipt changed*'
    (Get-Content $journal -Raw|ConvertFrom-Json).records.Count | Should -Be 0
  }
}
