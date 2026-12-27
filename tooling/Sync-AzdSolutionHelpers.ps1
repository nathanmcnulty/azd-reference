#Requires -Version 7.6
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string[]] $TargetPath,
    [switch] $Apply
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$reference = Split-Path -Parent $PSScriptRoot
$encoding = [Text.Encoding]::Latin1
$paths = [ordered]@{
    'scripts/Update-Solution.ps1' = 'Update-Solution.ps1'
    'scripts/Select-SharedWorkspace.ps1' = 'Select-SharedWorkspace.ps1'
    'scripts/solution_release.py' = 'solution_release.py'
    '.github/scripts/solution_release.py' = 'solution_release.py'
}

function Get-SolutionHelperBlob([string] $Repository, [string] $Blob) {
    git --no-replace-objects -C $Repository cat-file blob $Blob > $scratch
    $encoding.GetString([IO.File]::ReadAllBytes($scratch))
}

function Test-SafeHelperPath([string] $Root, [string] $Relative) {
    $path = Join-Path $Root $Relative
    $cursor = $Root
    foreach ($segment in $Relative.Split('/')) {
        $cursor = Join-Path $cursor $segment
        $item = Get-Item -LiteralPath $cursor -Force -ErrorAction SilentlyContinue
        if ($item -and (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
                ($item.PSIsContainer -ne ($cursor -ne $path)))) {
            return $false
        }
    }
    return $true
}

$scratch = [IO.Path]::GetTempFileName()
try {
    $canonical = @{}
    foreach ($name in ($paths.Values | Select-Object -Unique)) {
        $source = "tooling/solution/$name"
        $blob = git --no-replace-objects -C $reference rev-parse --verify "HEAD:${source}"
        $content = Get-SolutionHelperBlob $reference $blob
        # Read only version history on this Reference branch. A consumer-specific
        # variant has no matching blob and is never an automatic sync candidate.
        $history = @(git --no-replace-objects -C $reference log --format= --raw --no-abbrev --full-history -m HEAD -- $source)
        $past = @($history | ForEach-Object {
            if ($_ -match '^:\d+ \d+ [a-f0-9]+ (?<blob>[a-f0-9]*[1-9a-f][a-f0-9]*) [A-Z]') { $Matches.blob }
        } | Sort-Object -Unique)
        $canonical[$name] = @{ Blob = $blob; Content = $content; History = $past }
    }

    foreach ($target in $TargetPath) {
        $rootItem = Get-Item -LiteralPath $target -Force
        if (-not $rootItem.PSIsContainer -or ($rootItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "TargetPath must be a checkout directory: '$target'."
        }
        $root = $rootItem.FullName
        $gitRoot = git --no-optional-locks -C $root rev-parse --show-toplevel
        if ([IO.Path]::GetRelativePath($root, $gitRoot) -ne '.') {
            throw "TargetPath must be the root of the target checkout: '$target'."
        }
        $head = git --no-replace-objects -C $root rev-parse --verify HEAD
        $targets = @($paths.Keys)
        $committed = @{}
        foreach ($line in @(git --no-replace-objects -C $root ls-tree -r $head -- @targets)) {
            if ($line -match '^(?<mode>\d+) blob (?<blob>[a-f0-9]+)\t(?<path>.+)$') {
                $committed[$Matches.path] = @{ Mode = $Matches.mode; Blob = $Matches.blob }
            }
        }
        $staged = @(git --no-optional-locks -C $root diff --cached --no-renames --name-only -- @targets)
        foreach ($relative in $targets) {
            $path = Join-Path $root $relative
            $entry = $committed[$relative]
            if (-not $entry -and -not (Test-Path -LiteralPath $path) -and $relative -notin $staged) { continue }
            $desired = $canonical[$paths[$relative]]
            $state = if (-not (Test-SafeHelperPath $root $relative) -or ($entry -and $entry.Mode -notin '100644', '100755')) {
                'unsafe'
            }
            elseif ($relative -in $staged) { 'modified' }
            elseif (-not $entry) { 'untracked' }
            elseif (-not (Test-Path -LiteralPath $path -PathType Leaf)) { 'missing' }
            else {
                $working = $encoding.GetString([IO.File]::ReadAllBytes($path))
                $installed = Get-SolutionHelperBlob $root $entry.Blob
                if ($working.Replace("`r`n", "`n") -cne $installed.Replace("`r`n", "`n")) { 'modified' }
                elseif ($installed.Replace("`r`n", "`n") -ceq $desired.Content.Replace("`r`n", "`n")) { 'current' }
                elseif ($entry.Blob -cin $desired.History) { 'outdated' }
                else { 'diverged' }
            }
            if ($Apply -and $state -eq 'outdated') {
                $replacement = $desired.Content
                if ($working.Contains("`r`n") -and $working -notmatch '(?<!\r)\n|\r(?!\n)') {
                    $replacement = $replacement.Replace("`r`n", "`n").Replace("`n", "`r`n")
                }
                $pending = Join-Path (Split-Path -Parent $path) ".azd-helper-$([guid]::NewGuid())"
                try {
                    [IO.File]::WriteAllBytes($pending, $encoding.GetBytes($replacement))
                    # Recheck the exact bytes and path before replacing a reviewed copy.
                    if ((git --no-replace-objects -C $root rev-parse --verify HEAD) -cne $head -or
                        -not (Test-SafeHelperPath $root $relative) -or
                        $encoding.GetString([IO.File]::ReadAllBytes($path)) -cne $working -or
                        @(git --no-optional-locks -C $root diff --cached --name-only -- $relative).Count -ne 0) {
                        throw "The helper changed during sync: '$path'."
                    }
                    if (-not $IsWindows) {
                        [IO.File]::SetUnixFileMode($pending, [IO.File]::GetUnixFileMode($path))
                    }
                    [IO.File]::Move($pending, $path, $true)
                }
                finally {
                    [IO.File]::Delete($pending)
                }
                $state = 'updated'
            }
            [pscustomobject]@{
                checkout = $root
                path = $relative
                state = $state
                installedBlob = if ($entry) { $entry.Blob }
                referenceBlob = $desired.Blob
            }
        }
    }
}
finally {
    [IO.File]::Delete($scratch)
}
