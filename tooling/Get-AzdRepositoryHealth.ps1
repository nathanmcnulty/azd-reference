[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $PortfolioRoot,
    [switch] $ReadLiveRefs,
    [switch] $AsJson
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$gitPath = (Get-Command git -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source

function Invoke-LocalGit {
    param([string] $Checkout, [string[]] $Arguments, [ref] $ExitCode)

    # Suppress index refresh writes, filesystem monitor hooks and promisor fetches.
    $startInfo = [System.Diagnostics.ProcessStartInfo]::new($gitPath)
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    foreach ($argument in @('--no-optional-locks', '--no-lazy-fetch', '--literal-pathspecs', '-c', 'core.fsmonitor=false', '-C', $Checkout) + $Arguments) {
        $startInfo.ArgumentList.Add($argument)
    }

    # Clear repository-local overrides (git rev-parse --local-env-vars) and
    # discovery and namespace overrides from the child process only.
    foreach ($key in @(
        'GIT_ALTERNATE_OBJECT_DIRECTORIES', 'GIT_CONFIG', 'GIT_CONFIG_PARAMETERS',
        'GIT_CONFIG_COUNT', 'GIT_OBJECT_DIRECTORY', 'GIT_DIR', 'GIT_WORK_TREE',
        'GIT_IMPLICIT_WORK_TREE', 'GIT_GRAFT_FILE', 'GIT_INDEX_FILE',
        'GIT_NO_REPLACE_OBJECTS', 'GIT_REPLACE_REF_BASE', 'GIT_PREFIX',
        'GIT_SHALLOW_FILE', 'GIT_COMMON_DIR', 'GIT_NAMESPACE',
        'GIT_CEILING_DIRECTORIES', 'GIT_DISCOVERY_ACROSS_FILESYSTEM'
    )) {
        [void] $startInfo.Environment.Remove($key)
    }

    $process = [System.Diagnostics.Process]::Start($startInfo)
    try {
        $stderr = $process.StandardError.ReadToEndAsync()
        $output = $process.StandardOutput.ReadToEnd()
        $process.WaitForExit()
        $stderr.GetAwaiter().GetResult() | Out-Null
        if ($ExitCode) { $ExitCode.Value = $process.ExitCode }
        if ($process.ExitCode -eq 0 -and $output.Length) {
            $reader = [IO.StringReader]::new($output)
            while ($null -ne ($line = $reader.ReadLine())) { $line }
        }
    }
    finally {
        $process.Dispose()
    }
}

$root = Get-Item -LiteralPath $PortfolioRoot
if (-not $root.PSIsContainer -or ($root.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
    throw 'PortfolioRoot must be a directory without a symlink or junction at its root.'
}
if ($ReadLiveRefs -and -not (Get-Command gh -ErrorAction SilentlyContinue)) {
    throw 'ReadLiveRefs requires the GitHub CLI.'
}

$contracts = @{}
foreach ($name in 'github-governance-repositories', 'portfolio-consumers', 'repository-baseline') {
    $file = if ($name -eq 'portfolio-consumers') { 'consumers' } else { $name }
    $raw = Get-Content -LiteralPath (Join-Path $PSScriptRoot "../portfolio/$file.json") -Raw
    if (-not ($raw | Test-Json -SchemaFile (Join-Path $PSScriptRoot "../schemas/$name.schema.json"))) {
        throw "Invalid portfolio contract: $name"
    }
    $contracts[$name] = $raw | ConvertFrom-Json
}

$governed = $contracts['github-governance-repositories'].repositories
# The two workspace repositories outside the GitHub governance registry.
$additionalRepositories = @(
    @{ repository = 'https://github.com/nathanmcnulty/azd-website'; defaultBranch = 'main' }
    @{ repository = 'https://github.com/nathanmcnulty/azd-work-in-progress'; defaultBranch = 'main' }
)
$scope = @($governed) + @($additionalRepositories | Where-Object repository -NotIn $governed.repository)
$results = @(
    foreach ($entry in $scope | Sort-Object { $_.repository }) {
        $url = [string] $entry.repository
        $slug = $url.Substring('https://github.com/'.Length)
        $name = $slug.Split('/')[1]
        if ($name -cnotmatch '^azd-[a-z0-9-]+$') { throw "Unexpected checkout name: $name" }
        $expectedBranch = [string] $entry.defaultBranch
        $checkout = Get-Item -LiteralPath (Join-Path $root.FullName $name) -Force -ErrorAction SilentlyContinue
        $requiredPaths = @()
        $baselineState = 'outside-governance-registry'
        if ($url -in $governed.repository) {
            $requiredPaths += $contracts['repository-baseline'].requiredRepositoryFiles
            $baselineState = 'unavailable'
        }
        $requiredPaths += @($contracts['portfolio-consumers'].consumers |
            Where-Object repository -eq $url | ForEach-Object repositoryValidationWorkflow | Sort-Object -Unique)

        $row = [ordered]@{
            repository = $slug
            expectedDefaultBranch = $expectedBranch
            checkoutState = 'unavailable'
            branch = $null
            head = $null
            worktree = 'unavailable'
            cachedRef = "refs/remotes/origin/$expectedBranch"
            cachedTip = $null
            aheadOfCached = $null
            behindCached = $null
            committedBaseline = $baselineState
            missingCommittedPaths = @()
            liveRefState = 'not-requested'
            liveTip = $null
            cachedTipMatchesLive = $null
        }
        if ($checkout -and $checkout.PSIsContainer -and
            -not ($checkout.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            $top = Invoke-LocalGit $checkout.FullName @('rev-parse', '--show-toplevel')
            $origin = Invoke-LocalGit $checkout.FullName @('remote', 'get-url', 'origin')
            if ($top -and [IO.Path]::GetFullPath($top) -eq $checkout.FullName) {
                $row.checkoutState = 'origin-mismatch'
                if ($origin -in @($url, "$url.git", "git@github.com:$slug", "git@github.com:$slug.git")) {
                    $row.checkoutState = 'observed'
                    $row.head = Invoke-LocalGit $checkout.FullName @('rev-parse', '--verify', 'HEAD^{commit}')
                    $row.branch = Invoke-LocalGit $checkout.FullName @('symbolic-ref', '--quiet', '--short', 'HEAD')
                    # Git status can run configured clean filters while comparing files.
                    $gitExitCode = $null
                    $filters = @(Invoke-LocalGit $checkout.FullName @('config', '--name-only', '--get-regexp', '^filter\..*\.(clean|process)$') ([ref] $gitExitCode))
                    if ($filters.Count) { $row.worktree = 'external-filter-configured' }
                    elseif ($gitExitCode -eq 1) {
                        $status = @(Invoke-LocalGit $checkout.FullName @('status', '--porcelain=v1', '--untracked-files=normal', '--ignore-submodules=dirty') ([ref] $gitExitCode))
                        if ($gitExitCode -eq 0) {
                            $row.worktree = if ($status.Count) { 'dirty' } else { 'clean' }
                        }
                    }
                    $row.cachedTip = Invoke-LocalGit $checkout.FullName @('rev-parse', '--verify', "$($row.cachedRef)^{commit}")
                    if ($row.head -and $row.cachedTip) {
                        $shallow = Invoke-LocalGit $checkout.FullName @('rev-parse', '--is-shallow-repository')
                        if ($shallow -eq 'false' -or $row.head -eq $row.cachedTip) {
                            $counts = Invoke-LocalGit $checkout.FullName @('rev-list', '--left-right', '--count', "$($row.head)...$($row.cachedTip)")
                            if ($counts -match '^(\d+)\s+(\d+)$') {
                                $row.aheadOfCached = [long] $Matches[1]
                                $row.behindCached = [long] $Matches[2]
                            }
                        }
                    }
                    if ($row.head -and $requiredPaths.Count) {
                        $paths = @(Invoke-LocalGit $checkout.FullName (@('ls-tree', '-r', $row.head, '--') + $requiredPaths) ([ref] $gitExitCode))
                        if ($gitExitCode -eq 0) {
                            $regularFiles = @($paths | Where-Object { $_ -match '^100(644|755) blob ' } |
                                ForEach-Object { ($_ -split "`t", 2)[1] })
                            $row.missingCommittedPaths = @($requiredPaths | Where-Object { $_ -cnotin $regularFiles })
                            $row.committedBaseline = if ($row.missingCommittedPaths.Count) { 'findings' } else { 'paths-present' }
                        }
                    }
                }
            }
        }
        if ($ReadLiveRefs) {
            $row.liveRefState = 'unavailable'
            $encodedBranch = [uri]::EscapeDataString($expectedBranch)
            $tipLines = @(& gh api --hostname github.com --method GET "repos/$slug/git/ref/heads/$encodedBranch" --jq '.object.sha' 2>$null)
            if ($LASTEXITCODE -eq 0 -and $tipLines.Count -eq 1 -and $tipLines[0] -cmatch '\A[0-9a-f]{40}\z') {
                $tip = $tipLines[0]
                $row.liveRefState = 'observed'
                $row.liveTip = $tip
                if ($row.cachedTip) { $row.cachedTipMatchesLive = $row.cachedTip -ceq $tip }
            }
        }
        [pscustomobject] $row
    }
)

if ($AsJson) { ConvertTo-Json -InputObject $results -Depth 5 }
else { $results }
