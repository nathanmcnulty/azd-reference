#Requires -Version 7.6
<#
.SYNOPSIS
Create a self-contained solution in a new directory.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^azd-[a-z0-9]+(-[a-z0-9]+)*$', Options='None')][string] $Name,
    [Parameter(Mandatory)][string] $Destination,
    [switch] $CliOnly,
    [switch] $SharedWorkspace
)
$ErrorActionPreference = 'Stop'
$source = Join-Path (Split-Path $PSScriptRoot) skeleton
$target = New-Item -ItemType Directory -Path $Destination
foreach ($namePart in '.gitignore','.gitattributes','SECURITY.md','infra','scripts','azure.yaml','azd-permissions.json','azd-components.lock.json') {
    Copy-Item -LiteralPath (Join-Path $source $namePart) -Destination $target.FullName -Recurse
}
if (!$CliOnly) { Copy-Item -LiteralPath (Join-Path $source azd-gui.json) -Destination $target.FullName }
foreach ($file in 'azure.yaml','azd-permissions.json','scripts/Test-Deployment.ps1') {
    $path = Join-Path $target.FullName $file
    $text = [IO.File]::ReadAllText($path)
    [IO.File]::WriteAllText($path, $text.Replace('replace-with-solution-name',$Name).Replace('azd-reference-skeleton',$Name))
}
$workflows = New-Item -ItemType Directory -Path (Join-Path $target.FullName '.github/workflows')
Copy-Item -LiteralPath "$PSScriptRoot/solution/release.yml" -Destination $workflows.FullName
Copy-Item -LiteralPath "$PSScriptRoot/solution/validate.yml" -Destination $workflows.FullName
Copy-Item -LiteralPath "$PSScriptRoot/solution/solution_release.py" -Destination (Join-Path $target.FullName scripts)
Copy-Item -LiteralPath "$PSScriptRoot/solution/Update-Solution.ps1" -Destination (Join-Path $target.FullName scripts)
if ($SharedWorkspace) {
    Copy-Item -LiteralPath "$PSScriptRoot/solution/Select-SharedWorkspace.ps1" -Destination (Join-Path $target.FullName scripts)
}
Copy-Item -LiteralPath "$PSScriptRoot/../.github/workflows/dependency-review.yml" -Destination $workflows.FullName
$target.FullName
