#Requires -Version 7.6
# Reproduce the independent host contracts from a full Reference clone, without running hooks.
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
# These digests are from the standalone locks listed in docs/maester-validation.md.
$contracts = @(
    @{
        Version = '1.1.0'
        Revision = '867ff96cf4fa2eff930ed5dedc46f9cb3b952047'
        Digest = '46c12bc5d10e9df4528f24cdf523c2d544672015274e216eb0144cc3951df230'
    }
    @{
        Version = '3.2.0'
        Revision = '7165cf937b625eefc4a48a9091baf56c8b820dae'
        Digest = '0508b22802dbd68c82ba03eaae236562ee3233223f61d22ddab28adc1e2474d2'
    }
    @{
        Version = '4.6.0'
        Revision = '3d460b06a603b198772b55ee8626d4409c8efbec'
        Digest = '19da325eeaa1f82f3cf754b9d4bbd6f284ab873e676595d1a871df03f76b6512'
    }
)

foreach ($contract in $contracts) {
    $revision = $contract.Revision
    & git -C $root merge-base --is-ancestor $revision HEAD
    if ($LASTEXITCODE -ne 0) {
        throw "Missing Maester hook history for $revision. Use a full Reference checkout."
    }
    $target = [IO.Directory]::CreateTempSubdirectory('maester-hooks-').FullName
    try {
        & (Join-Path $root 'tooling/Sync-AzdComponent.ps1') -Component maester-azd-hooks `
            -Revision $revision -TargetPath $target | Out-Null
        $lock = Get-Content (Join-Path $target 'azd-components.lock.json') -Raw | ConvertFrom-Json
        $component = $lock.components[0]
        if ($lock.components.Count -ne 1 -or $component.id -cne 'maester-azd-hooks' -or
            $component.version -cne $contract.Version -or $component.sourceRevision -cne $revision) {
            throw "Unexpected Maester hook lock at $revision."
        }
        & (Join-Path $root 'tooling/Test-AzdComponentDrift.ps1') -TargetPath $target -Quiet
        [string[]] $rows = foreach ($file in $component.files) {
            $hash = (Get-FileHash -LiteralPath (Join-Path $target $file.target) -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($hash -cne $file.sha256) { throw "Byte mismatch for $($file.target) at $revision." }
            "$($file.source)`t$($file.target)`t$hash`n"
        }
        [Array]::Sort($rows, [StringComparer]::Ordinal)
        $bytes = [Text.Encoding]::UTF8.GetBytes(($rows -join ''))
        $digest = [Convert]::ToHexStringLower([Security.Cryptography.SHA256]::HashData($bytes))
        if ($digest -cne $contract.Digest) { throw "Host mapping or payload mismatch at $revision." }
        Write-Output "Reproduced maester-azd-hooks $($contract.Version) ($($rows.Count) files)."
    }
    finally {
        Remove-Item -LiteralPath $target -Recurse -Force
    }
}
