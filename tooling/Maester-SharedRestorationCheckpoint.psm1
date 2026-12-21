#Requires -Version 7.6
# Records review evidence only. This module has no provider transport.
Set-StrictMode -Version Latest
$script:CheckpointPlanModule = Import-Module (Join-Path $PSScriptRoot 'Maester-SharedRestorationPlan.psm1') -PassThru

function Assert-RestorationCheckpointBinding {
  param([Collections.IDictionary]$Binding)
  $hashFields = @('targetHash','journalHash','planHash','approvalHash','beforeHash','afterHash','versionHash')
  & $script:CheckpointPlanModule {
    param($value,$fields)
    Assert-SharedFieldSet $value ($fields + @('operationId','approvalExpiresUtc'))
    $null = Assert-SharedTime $value.approvalExpiresUtc
  } $Binding $hashFields
  foreach ($field in $hashFields) {
    if ($Binding[$field] -isnot [string] -or $Binding[$field] -cnotmatch '\A[0-9a-f]{64}\z') {
      throw 'Checkpoint requires exact SHA-256 digests without provider values.'
    }
  }
  if ($Binding.operationId -isnot [string] -or $Binding.operationId -cnotmatch '\A[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\z' -or
      $Binding.operationId -ceq [guid]::Empty.ToString()) { throw 'Checkpoint requires an exact operation ID.' }
  if ($Binding.beforeHash -ceq $Binding.afterHash) { throw 'A no-op does not require a restoration checkpoint.' }
}

function Add-RestorationCheckpointEvent {
  param([IO.FileStream]$Stream,[Collections.IDictionary]$Entry)
  $bytes = [Text.UTF8Encoding]::new($false).GetBytes((ConvertTo-Json $Entry -Depth 8 -Compress) + "`n")
  if ($Stream.Length + $bytes.Length -gt 1048576) { throw 'Restoration checkpoint reached its evidence limit.' }
  $Stream.Write($bytes)
  $Stream.Flush($true)
}

function Get-RestorationCheckpointStatus {
  param([Collections.IDictionary]$Binding,[string]$State,[AllowEmptyString()][string]$CurrentHash)
  if ($State -ceq 'unknown') { return 'readbackUnknown' }
  if ($State -ceq 'absent') { return 'targetAbsentNotRestored' }
  if ($CurrentHash -ceq $Binding.beforeHash) { return 'beforeObservedNotRestoreProof' }
  if ($CurrentHash -ceq $Binding.afterHash) { return 'afterObservedNewReviewRequired' }
  return 'concurrentChangeConflict'
}

function Update-MaesterSharedRestorationCheckpoint {
  [CmdletBinding(DefaultParameterSetName='Read')]
  param(
    [Parameter(Mandatory,ParameterSetName='Initialize')][switch]$Initialize,
    [Parameter(Mandatory,ParameterSetName='Observe')]
    [ValidateSet('present','absent','unknown')][string]$ObservedState,
    [Parameter(ParameterSetName='Observe')]
    [ValidatePattern('\A[0-9a-f]{64}\z')][string]$CurrentHash,
    [Parameter(Mandatory)][string]$Directory,
    [Parameter(Mandatory)][Collections.IDictionary]$Binding,
    [DateTimeOffset]$Now = [DateTimeOffset]::UtcNow
  )
  $ErrorActionPreference = 'Stop'
  Assert-RestorationCheckpointBinding $Binding
  $at = $Now.ToUniversalTime().ToString('o')
  $path = Join-Path ([IO.Path]::GetFullPath($Directory)) "$($Binding.targetHash).jsonl"
  if (-not [IO.Directory]::Exists([IO.Path]::GetDirectoryName($path))) { throw 'Provide an existing private checkpoint directory.' }
  if ($Initialize -and $Now -ge [DateTimeOffset]::ParseExact($Binding.approvalExpiresUtc, 'o', [Globalization.CultureInfo]::InvariantCulture)) {
    throw 'Expired approval evidence cannot open a pending checkpoint.'
  }
  if ($PSCmdlet.ParameterSetName -ceq 'Observe' -and
      (($ObservedState -ceq 'present') -ne $PSBoundParameters.ContainsKey('CurrentHash'))) {
    throw 'Only a present observation requires a current-state digest.'
  }
  $options = [IO.FileStreamOptions]@{
    Mode = if ($Initialize) { [IO.FileMode]::CreateNew } else { [IO.FileMode]::Open }
    Access = if ($PSCmdlet.ParameterSetName -ceq 'Read') { [IO.FileAccess]::Read } else { [IO.FileAccess]::ReadWrite }
    Share = [IO.FileShare]::None
  }
  if ($Initialize -and -not $IsWindows) {
    $options.UnixCreateMode = [IO.UnixFileMode]::UserRead -bor [IO.UnixFileMode]::UserWrite
  }
  $stream = [IO.FileStream]::new($path, $options)
  try {
    $status = 'pendingReconciliation'
    if ($Initialize) {
      Add-RestorationCheckpointEvent $stream ([ordered]@{kind='Pending';schemaVersion='1.0';binding=$Binding;recordedUtc=$at})
    } else {
      if ($stream.Length -lt 1 -or $stream.Length -gt 1048576) { throw 'Restoration checkpoint has an invalid size.' }
      $reader = [IO.StreamReader]::new($stream, [Text.UTF8Encoding]::new($false,$true), $false, 4096, $true)
      try { $text = $reader.ReadToEnd() } finally { $reader.Dispose() }
      if (-not $text.EndsWith("`n", [StringComparison]::Ordinal)) { throw 'Restoration checkpoint ends with an incomplete record.' }
      $records = @($text.TrimEnd("`n").Split("`n") | ConvertFrom-Json -AsHashtable -Depth 12 -DateKind String)
      $latest = & $script:CheckpointPlanModule {
        param($records,$binding,$now)
        $pending = $records[0]
        Assert-SharedFieldSet $pending @('kind','schemaVersion','binding','recordedUtc')
        if ($pending.kind -isnot [string] -or $pending.kind -cne 'Pending' -or
            $pending.schemaVersion -isnot [string] -or $pending.schemaVersion -cne '1.0' -or
            -not (Test-SharedCanonicalEquality $pending.binding $binding)) { throw 'Checkpoint does not bind the exact pending intent.' }
        $last = Assert-SharedTime $pending.recordedUtc
        for ($i = 1; $i -lt $records.Count; $i++) {
          $entry = $records[$i]
          Assert-SharedFieldSet $entry @('kind','recordedUtc','state','currentHash')
          $time = Assert-SharedTime $entry.recordedUtc
          if ($entry.kind -isnot [string] -or $entry.kind -cne 'Observation' -or $time -lt $last -or
              $entry.state -isnot [string] -or $entry.state -cnotin @('present','absent','unknown') -or
              ($entry.state -ceq 'present' -and ($entry.currentHash -isnot [string] -or $entry.currentHash -cnotmatch '\A[0-9a-f]{64}\z')) -or
              ($entry.state -cne 'present' -and $null -ne $entry.currentHash)) {
            throw 'Checkpoint contains invalid or out-of-order observation evidence.'
          }
          $last = $time
        }
        if ($last -gt $now) { throw 'Checkpoint evidence is later than the current observation.' }
        $records[-1]
      } $records $Binding $Now
      if ($PSCmdlet.ParameterSetName -ceq 'Observe') {
        $state = $ObservedState.ToLowerInvariant()
        $hash = if ($state -ceq 'present') { $CurrentHash }
        $status = Get-RestorationCheckpointStatus $Binding $state $hash
        if ($latest.kind -ceq 'Pending' -or $latest.state -cne $state -or $latest.currentHash -cne $hash) {
          Add-RestorationCheckpointEvent $stream ([ordered]@{kind='Observation';recordedUtc=$at;state=$state;currentHash=$hash})
        }
      } elseif ($latest.kind -ceq 'Observation') {
        $status = Get-RestorationCheckpointStatus $Binding $latest.state $latest.currentHash
      }
    }
    [pscustomobject]@{state=$status;executable=$false;mutationAllowed=$false;retryAllowed=$false}
  } finally {
    $stream.Dispose()
  }
}

Export-ModuleMember -Function Update-MaesterSharedRestorationCheckpoint
