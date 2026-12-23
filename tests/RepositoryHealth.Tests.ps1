Describe 'Repository health evidence' {
    BeforeAll {
        $originalGlobalConfig = $env:GIT_CONFIG_GLOBAL
        $originalNoSystemConfig = $env:GIT_CONFIG_NOSYSTEM
        $env:GIT_CONFIG_GLOBAL = Join-Path $TestDrive 'empty.gitconfig'
        $env:GIT_CONFIG_NOSYSTEM = '1'
        $tool = Join-Path $PSScriptRoot '../tooling/Get-AzdRepositoryHealth.ps1'
        $root = Join-Path $TestDrive 'portfolio'
        $checkout = Join-Path $root 'azd-auth-notifications'
        $wrongOrigin = Join-Path $root 'azd-pim'

        function Invoke-FixtureGit {
            param([string] $Path, [string[]] $Arguments)
            & git -C $Path @Arguments
            if ($LASTEXITCODE -ne 0) { throw "Fixture git failed: $Arguments" }
        }

        New-Item -ItemType Directory -Path $checkout, $wrongOrigin | Out-Null
        Invoke-FixtureGit $checkout @('init', '--quiet', '--initial-branch=main')
        Invoke-FixtureGit $checkout @('config', 'user.name', 'Repository health fixture')
        Invoke-FixtureGit $checkout @('config', 'user.email', 'fixture@example.invalid')
        Invoke-FixtureGit $checkout @('config', 'commit.gpgsign', 'false')
        Invoke-FixtureGit $checkout @('remote', 'add', 'origin', 'https://github.com/nathanmcnulty/azd-auth-notifications.git')
        Invoke-FixtureGit $checkout @('commit', '--quiet', '--allow-empty', '-m', 'Base')
        Invoke-FixtureGit $checkout @('commit', '--quiet', '--allow-empty', '-m', 'Cached tip')
        Invoke-FixtureGit $checkout @('update-ref', 'refs/remotes/origin/main', 'HEAD')
        Invoke-FixtureGit $checkout @('switch', '--quiet', '-c', 'local-review', 'HEAD^')
        Invoke-FixtureGit $checkout @('commit', '--quiet', '--allow-empty', '-m', 'Local work')
        Set-Content -LiteralPath (Join-Path $checkout 'LICENSE') -Value 'untracked'
        Invoke-FixtureGit $wrongOrigin @('init', '--quiet')
        Invoke-FixtureGit $wrongOrigin @('remote', 'add', 'origin', 'https://github.com/example/azd-pim.git')

        $index = Join-Path $checkout '.git/index'
        $indexHashBefore = (Get-FileHash -LiteralPath $index).Hash
        $indexWriteTimeBefore = (Get-Item -LiteralPath $index).LastWriteTimeUtc
        $rows = & $tool -PortfolioRoot $root -AsJson | ConvertFrom-Json
        $row = $rows | Where-Object repository -eq 'nathanmcnulty/azd-auth-notifications'
    }

    AfterAll {
        $env:GIT_CONFIG_GLOBAL = $originalGlobalConfig
        $env:GIT_CONFIG_NOSYSTEM = $originalNoSystemConfig
    }

    It 'reports local divergence and distinguishes committed files from untracked files' {
        $row.branch | Should -Be 'local-review'
        $row.aheadOfCached | Should -Be 1
        $row.behindCached | Should -Be 1
        $row.worktree | Should -Be 'dirty'
        $row.committedBaseline | Should -Be 'findings'
        $row.missingCommittedPaths | Should -Contain 'LICENSE'
        $row.missingCommittedPaths | Should -Contain '.github/workflows/validate.yml'
        $row.liveRefState | Should -Be 'not-requested'
        $row.cachedTipMatchesLive | Should -BeNullOrEmpty
        (Get-FileHash -LiteralPath $index).Hash | Should -Be $indexHashBefore
        (Get-Item -LiteralPath $index).LastWriteTimeUtc | Should -Be $indexWriteTimeBefore
    }

    It 'retains missing checkouts and withholds evidence for mismatched origins' {
        $rows.Count | Should -Be 25
        $gui = $rows | Where-Object repository -eq 'nathanmcnulty/azd-gui'
        $gui.checkoutState | Should -Be 'unavailable'
        $gui.committedBaseline | Should -Be 'unavailable'
        $mismatch = $rows | Where-Object repository -eq 'nathanmcnulty/azd-pim'
        $mismatch.checkoutState | Should -Be 'origin-mismatch'
        $mismatch.worktree | Should -Be 'unavailable'
        $mismatch.cachedTip | Should -BeNullOrEmpty
        $website = $rows | Where-Object repository -eq 'nathanmcnulty/azd-website'
        $website.checkoutState | Should -Be 'unavailable'
        $website.committedBaseline | Should -Be 'outside-governance-registry'
    }

    It 'ignores an alternate index without changing the parent environment or either index' {
        $alternateIndex = Join-Path $TestDrive 'alternate.index'
        $untracked = Join-Path $checkout 'LICENSE'
        $originalIndex = $env:GIT_INDEX_FILE
        try {
            $env:GIT_INDEX_FILE = $alternateIndex
            Invoke-FixtureGit $checkout @('add', '--', 'LICENSE')
            Remove-Item -LiteralPath $untracked
            Invoke-FixtureGit $checkout @('status', '--porcelain=v1') | Should -Contain 'AD LICENSE'
            $alternateHash = (Get-FileHash -LiteralPath $alternateIndex).Hash
            $alternateWriteTime = (Get-Item -LiteralPath $alternateIndex).LastWriteTimeUtc

            $isolated = & $tool -PortfolioRoot $root | Where-Object repository -eq $row.repository
            $isolated.worktree | Should -Be 'clean'
            $env:GIT_INDEX_FILE | Should -BeExactly $alternateIndex
            (Get-FileHash -LiteralPath $alternateIndex).Hash | Should -Be $alternateHash
            (Get-Item -LiteralPath $alternateIndex).LastWriteTimeUtc | Should -Be $alternateWriteTime
            (Get-FileHash -LiteralPath $index).Hash | Should -Be $indexHashBefore
            (Get-Item -LiteralPath $index).LastWriteTimeUtc | Should -Be $indexWriteTimeBefore
        }
        finally {
            $env:GIT_INDEX_FILE = $originalIndex
            Set-Content -LiteralPath $untracked -Value 'untracked'
        }
    }

    It 'ignores repository selection overrides without changing the parent environment' {
        $originalGitDir = $env:GIT_DIR
        $originalCommonDir = $env:GIT_COMMON_DIR
        $originalWorkTree = $env:GIT_WORK_TREE
        $otherGitDir = Join-Path $wrongOrigin '.git'
        try {
            $env:GIT_DIR = $otherGitDir
            $env:GIT_COMMON_DIR = $otherGitDir
            $env:GIT_WORK_TREE = $wrongOrigin
            $isolated = & $tool -PortfolioRoot $root | Where-Object repository -eq $row.repository
            $isolated.checkoutState | Should -Be 'observed'
            $isolated.head | Should -BeExactly $row.head
            $isolated.cachedTip | Should -BeExactly $row.cachedTip
            $isolated.worktree | Should -Be 'dirty'
            $env:GIT_DIR | Should -BeExactly $otherGitDir
            $env:GIT_COMMON_DIR | Should -BeExactly $otherGitDir
            $env:GIT_WORK_TREE | Should -BeExactly $wrongOrigin
        }
        finally {
            $env:GIT_DIR = $originalGitDir
            $env:GIT_COMMON_DIR = $originalCommonDir
            $env:GIT_WORK_TREE = $originalWorkTree
        }
    }

    It 'validates live ref output for <case>' -ForEach @(
        @{ case = 'a single SHA'; lines = @('sha'); exitCode = 0; state = 'observed' }
        @{ case = 'mixed output'; lines = @('diagnostic', 'sha'); exitCode = 0; state = 'unavailable' }
        @{ case = 'empty output'; lines = @(); exitCode = 0; state = 'unavailable' }
        @{ case = 'a SHA with a nonzero exit'; lines = @('sha'); exitCode = 1; state = 'unavailable' }
    ) {
        function gh {
            $global:LASTEXITCODE = $exitCode
            if ($state -eq 'unavailable') { Write-Error 'fixture gh stderr' -ErrorAction Continue }
            foreach ($line in $lines) {
                if ($line -eq 'sha') { $row.cachedTip }
                else { $line }
            }
        }

        $originalExitCode = $global:LASTEXITCODE
        try {
            $json = @(& $tool -PortfolioRoot $root -ReadLiveRefs -AsJson *>&1)
            $json.Count | Should -Be 1
            $live = $json[0] | ConvertFrom-Json | Where-Object repository -eq $row.repository
            $live.liveRefState | Should -BeExactly $state
            if ($state -eq 'observed') {
                $live.liveTip | Should -BeExactly $row.cachedTip
                $live.cachedTipMatchesLive | Should -BeTrue
            }
            else {
                ($null -eq $live.liveTip) | Should -BeTrue
                ($null -eq $live.cachedTipMatchesLive) | Should -BeTrue
            }
        }
        finally {
            $global:LASTEXITCODE = $originalExitCode
        }
    }

    It 'leaves status unavailable when an executable clean filter is configured' {
        Invoke-FixtureGit $checkout @('config', 'filter.fixture.clean', 'fixture-filter-must-not-run')
        $filtered = & $tool -PortfolioRoot $root | Where-Object repository -eq $row.repository
        $filtered.worktree | Should -Be 'external-filter-configured'
        $filtered.aheadOfCached | Should -Be 1
    }
}
