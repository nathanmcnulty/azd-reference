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
        $rows.Count | Should -Be 24
        $mismatch = $rows | Where-Object repository -eq 'nathanmcnulty/azd-pim'
        $mismatch.checkoutState | Should -Be 'origin-mismatch'
        $mismatch.worktree | Should -Be 'unavailable'
        $mismatch.cachedTip | Should -BeNullOrEmpty
        $website = $rows | Where-Object repository -eq 'nathanmcnulty/azd-website'
        $website.checkoutState | Should -Be 'unavailable'
        $website.committedBaseline | Should -Be 'outside-governance-registry'
    }

    It 'leaves status unavailable when an executable clean filter is configured' {
        Invoke-FixtureGit $checkout @('config', 'filter.fixture.clean', 'fixture-filter-must-not-run')
        $filtered = & $tool -PortfolioRoot $root | Where-Object repository -eq $row.repository
        $filtered.worktree | Should -Be 'external-filter-configured'
        $filtered.aheadOfCached | Should -Be 1
    }
}
