BeforeAll {
  Import-Module (Join-Path $PSScriptRoot '../tooling/Maester-SharedRestorationCheckpoint.psm1') -Force
}

Describe 'Durable shared restoration retry evidence' {
  BeforeEach {
    $now = [DateTimeOffset]::Parse('2026-12-21T10:00:00+00:00')
    $binding = @{
      operationId='11111111-1111-4111-8111-111111111111';targetHash=('a'*64);journalHash=('b'*64)
      planHash=('c'*64);approvalHash=('d'*64);beforeHash=('e'*64);afterHash=('f'*64);versionHash=('0'*64)
      approvalExpiresUtc=$now.AddMinutes(10).ToString('o')
    }
    $directory = Join-Path $TestDrive ([guid]::NewGuid().ToString())
    $null = New-Item -ItemType Directory -Path $directory
    $file = Join-Path $directory "$($binding.targetHash).jsonl"
    $options = @{Directory=$directory;Binding=$binding;Now=$now}
  }

  It 'durably reserves one pending attempt per target and refuses replacement after reopening' {
    $pending = Update-MaesterSharedRestorationCheckpoint -Initialize @options
    $pending.state | Should -BeExactly 'pendingReconciliation'
    $pending.executable | Should -BeFalse
    $original = Get-Content -LiteralPath $file -Raw
    (Update-MaesterSharedRestorationCheckpoint @options).state | Should -BeExactly 'pendingReconciliation'
    { Update-MaesterSharedRestorationCheckpoint -Initialize @options } | Should -Throw
    $binding.operationId = '22222222-2222-4222-8222-222222222222'
    { Update-MaesterSharedRestorationCheckpoint -Initialize @options } | Should -Throw
    (Get-Content -LiteralPath $file -Raw) | Should -BeExactly $original
    if (-not $IsWindows) {
      [IO.File]::GetUnixFileMode($file) | Should -Be ([IO.UnixFileMode]::UserRead -bor [IO.UnixFileMode]::UserWrite)
    }
  }

  It 'records <case> as review-only and never permits retry' -ForEach @(
    @{case='lost acknowledgement and unknown readback';observed='unknown';field='';expected='readbackUnknown'}
    @{case='target absence';observed='absent';field='';expected='targetAbsentNotRestored'}
    @{case='beforestate after lost acknowledgement';observed='present';field='beforeHash';expected='beforeObservedNotRestoreProof'}
    @{case='unchanged afterstate';observed='present';field='afterHash';expected='afterObservedNewReviewRequired'}
    @{case='unrelated concurrent edit';observed='present';field='targetHash';expected='concurrentChangeConflict'}
  ) {
    $null = Update-MaesterSharedRestorationCheckpoint -Initialize @options
    $firstLine = Get-Content -LiteralPath $file
    $readback = @{ObservedState=$observed}
    if ($field) { $readback.CurrentHash = $binding[$field] }
    $options.Now = $now.AddMinutes(11)
    $result = Update-MaesterSharedRestorationCheckpoint @readback @options
    $result.state | Should -BeExactly $expected
    $result.mutationAllowed | Should -BeFalse
    $result.retryAllowed | Should -BeFalse
    $result.executable | Should -BeFalse
    (Update-MaesterSharedRestorationCheckpoint @options).state | Should -BeExactly $expected
    $lines = @(Get-Content -LiteralPath $file)
    $lines.Count | Should -Be 2
    $lines[0] | Should -BeExactly $firstLine
    $null = Update-MaesterSharedRestorationCheckpoint @readback @options
    @(Get-Content -LiteralPath $file).Count | Should -Be 2
    { Update-MaesterSharedRestorationCheckpoint -Initialize @options } | Should -Throw
  }

  It 'refuses a changed approval, operation, or target binding and preserves the file' {
    $null = Update-MaesterSharedRestorationCheckpoint -Initialize @options
    $original = Get-Content -LiteralPath $file -Raw
    $binding.approvalHash = '1'*64
    { Update-MaesterSharedRestorationCheckpoint -ObservedState unknown @options } | Should -Throw '*exact pending intent*'
    (Get-Content -LiteralPath $file -Raw) | Should -BeExactly $original
  }

  It 'refuses to append to an uncertain or torn write' {
    $null = Update-MaesterSharedRestorationCheckpoint -Initialize @options
    [IO.File]::AppendAllText($file, '{"kind":')
    $original = Get-Content -LiteralPath $file -Raw
    { Update-MaesterSharedRestorationCheckpoint -ObservedState unknown @options } | Should -Throw '*incomplete record*'
    { Update-MaesterSharedRestorationCheckpoint -Initialize @options } | Should -Throw
    (Get-Content -LiteralPath $file -Raw) | Should -BeExactly $original
  }

  It 'does not pick up an attempt while another process has exclusive use' {
    $null = Update-MaesterSharedRestorationCheckpoint -Initialize @options
    $stream = [IO.FileStream]::new($file, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]::None)
    try {
      { Update-MaesterSharedRestorationCheckpoint -ObservedState unknown @options } | Should -Throw
    } finally { $stream.Dispose() }
    (Update-MaesterSharedRestorationCheckpoint @options).state | Should -BeExactly 'pendingReconciliation'
  }

  It 'refuses expired approval, unknown fields and no-op attempts before creating evidence' {
    $options.Now = $now.AddMinutes(10)
    { Update-MaesterSharedRestorationCheckpoint -Initialize @options } | Should -Throw '*Expired approval*'
    $options.Now = $now
    $binding.accessToken = 'synthetic-secret'
    { Update-MaesterSharedRestorationCheckpoint -Initialize @options } | Should -Throw '*unsupported field*'
    $binding.Remove('accessToken')
    $binding.afterHash = $binding.beforeHash
    { Update-MaesterSharedRestorationCheckpoint -Initialize @options } | Should -Throw '*no-op*'
    Test-Path -LiteralPath $file | Should -BeFalse
  }

  It 'preserves a chronology of distinct observations and refuses a stale timestamp' {
    $null = Update-MaesterSharedRestorationCheckpoint -Initialize @options
    $options.Now = $now.AddSeconds(3)
    $null = Update-MaesterSharedRestorationCheckpoint -ObservedState unknown @options
    $options.Now = $now.AddSeconds(2)
    { Update-MaesterSharedRestorationCheckpoint -ObservedState present -CurrentHash $binding.beforeHash @options } | Should -Throw '*later than the current observation*'
    $options.Now = $now.AddSeconds(4)
    $null = Update-MaesterSharedRestorationCheckpoint -ObservedState present -CurrentHash $binding.beforeHash @options
    $events = @(Get-Content -LiteralPath $file | ConvertFrom-Json -AsHashtable)
    $events.kind | Should -BeExactly @('Pending','Observation','Observation')
    $events[1].state | Should -BeExactly 'unknown'
    $events[2].currentHash | Should -BeExactly $binding.beforeHash
  }
}
