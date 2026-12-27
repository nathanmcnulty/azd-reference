Describe 'Independent solution maintenance' {
    BeforeAll {
        $root = Split-Path $PSScriptRoot
        $source = Join-Path $TestDrive source
        $project = Join-Path $TestDrive project
        $script:upgrade = Join-Path $root 'tooling/solution/Update-Solution.ps1'
        & "$root/tooling/New-AzdSolution.ps1" -Name azd-sample -Destination $source
        $manifest = Join-Path $source 'azure.yaml'
        [IO.File]::WriteAllText($manifest, [IO.File]::ReadAllText($manifest).Replace('template: azd-sample@', 'template: example/azd-sample@'))
        $PSNativeCommandUseErrorActionPreference = $true
        git init -q $source
        git -C $source config user.name Test
        git -C $source config user.email test@example.invalid
        git -C $source add .
        git -C $source -c commit.gpgsign=false commit -qm initial
        git -C $source tag --no-sign v0.1.0
        git clone -q $source $project
        (Get-Content "$source/azure.yaml" -Raw).Replace('@0.1.0','@0.2.0-rc.1') | Set-Content -NoNewline "$source/azure.yaml"
        git -C $source add azure.yaml
        git -C $source -c commit.gpgsign=false commit -qm prerelease
        git -C $source tag --no-sign v0.2.0-rc.1
        (Get-Content "$source/azure.yaml" -Raw).Replace('@0.2.0-rc.1','@0.2.0') | Set-Content -NoNewline "$source/azure.yaml"
        Set-Content "$source/CHANGELOG.md" 'Release'
        Set-Content "$source/.github/workflows/release-only.yml" 'name: Release only'
        git -C $source add .
        git -C $source -c commit.gpgsign=false commit -qm upgrade
        git -C $source tag --no-sign -a v0.2.0 -m 'Review this transition.' -m 'Azd-Impact: permissions'
        Push-Location $source
        try {
            $script:metadata = python3 -c 'import scripts.solution_release as m, json; print(json.dumps(m.release("0.2.0", m.git("rev-parse", "HEAD"), "permissions", "Review consent")))' | ConvertFrom-Json
        } finally { Pop-Location }
        $variables = Join-Path $project '.azure/test/.env'
        New-Item -ItemType Directory -Path (Split-Path $variables) -Force
        Set-Content $variables 'NONSECRET=preserved'
        Add-Content "$project/infra/main.bicep" '// administrator changes'
    }
    It 'publishes a direct solution transition with separate impact flags' {
        $script:metadata.schemaVersion | Should -Be 1
        $script:metadata.version | Should -Be '0.2.0'
        $script:metadata.transitions.Count | Should -Be 1
        $script:metadata.transitions[0].from | Should -Be '0.1.0'
        $script:metadata.transitions[0].permissionsChanged | Should -BeTrue
        $script:metadata.transitions[0].configurationChanged | Should -BeFalse
        $script:metadata.transitions[0].breaking | Should -BeFalse
        $script:metadata.transitions[0].notes | Should -Be 'Review consent'
    }
    It 'uses manual review by default and binds opted-in notices to the annotated tag object' {
        $generator = Join-Path $root 'tooling/solution/solution_release.py'
        $PSNativeCommandUseErrorActionPreference = $false
        Push-Location -LiteralPath $source
        try {
            $revision = git rev-parse HEAD
            $tagObject = git rev-parse refs/tags/v0.2.0
            $manual = & python3 -B $generator --template-notice 0.2.0 $revision | ConvertFrom-Json
            $manual.transitions[0].breaking | Should -BeTrue
            $explicit = & python3 -B $generator --template-notice 0.2.0 $revision routine | ConvertFrom-Json
            $explicit.transitions[0].breaking | Should -BeFalse
            @(& python3 -B $generator --template-notice 0.2.1 $revision).Count | Should -Be 0
            $tagged = & python3 -B $generator --from-tag v0.2.0 $revision $tagObject | ConvertFrom-Json
            $tagged.transitions[0].permissionsChanged | Should -BeTrue
            $tagged.transitions[0].notes | Should -BeExactly 'Review this transition.'
            $null = & python3 -B $generator --from-tag v0.2.0 $revision ('0' * 40) 2>$null
            $LASTEXITCODE | Should -Not -Be 0
            $null = & python3 -B $generator --from-tag v0.1.0 (git rev-parse v0.1.0) 2>$null
            $LASTEXITCODE | Should -Not -Be 0
        } finally { Pop-Location }
    }

    It 'upgrades a repository-prefixed prerelease to the matching stable release' {
        $prerelease = Join-Path $TestDrive prereleaseProject
        git clone -q --branch v0.2.0-rc.1 $source $prerelease
        Push-Location -LiteralPath $prerelease
        try {
            & $script:upgrade -Source $source -From v0.2.0-rc.1 -To v0.2.0 -Apply
            Get-Content -LiteralPath azure.yaml -Raw | Should -Match 'template: example/azd-sample@0\.2\.0\r?\n'
        } finally { Pop-Location }
    }

    It 'previews, refuses conflicts, and applies without overwriting environment or local configuration' {
        Push-Location $project
        try {
            & $script:upgrade $source v0.1.0 v0.2.0
            Test-Path CHANGELOG.md | Should -BeFalse
            Set-Content CHANGELOG.md 'local file'
            { & $script:upgrade $source v0.1.0 v0.2.0 -Apply } | Should -Throw
            Get-Content CHANGELOG.md | Should -Be 'local file'
            Remove-Item -LiteralPath CHANGELOG.md
            & $script:upgrade $source v0.1.0 v0.2.0 -Apply
            Get-Content CHANGELOG.md | Should -Be 'Release'
            Get-Content $variables | Should -Be 'NONSECRET=preserved'
            Get-Content infra/main.bicep -Tail 1 | Should -Be '// administrator changes'
            { & $script:upgrade $source v0.1.0 v0.2.0 -Apply } | Should -Throw
        } finally { Pop-Location }
    }

    It 'upgrades an initialized CRLF template without Git metadata and preserves local state' {
        $standalone = Join-Path $TestDrive standalone
        New-Item -ItemType Directory -Path $standalone | Out-Null
        git clone -q --branch v0.1.0 $source (Join-Path $TestDrive baseline)
        Get-ChildItem -LiteralPath (Join-Path $TestDrive baseline) -Force |
            Where-Object Name -ne '.git' | Copy-Item -Destination $standalone -Recurse
        $manifest = Join-Path $standalone azure.yaml
        $original = [IO.File]::ReadAllText($manifest).Replace("`r`n", "`n").Replace("`n", "`r`n")
        [IO.File]::WriteAllText($manifest, $original)
        $environment = Join-Path $standalone '.azure/pilot.v1(test)/.env'
        $report = Join-Path $standalone 'reports/local.json'
        foreach ($path in $environment, $report) {
            New-Item -ItemType Directory -Path (Split-Path $path) -Force | Out-Null
            [IO.File]::WriteAllText($path, 'local state')
        }
        Push-Location $standalone
        try {
            & $script:upgrade $source v0.1.0 v0.2.0
            [IO.File]::ReadAllText($manifest) | Should -BeExactly $original
            $changed = $original.Replace('  provider: bicep', '  provider: locally-edited')
            [IO.File]::WriteAllText($manifest, $changed)
            { & $script:upgrade $source v0.1.0 v0.2.0 -Apply } | Should -Throw
            [IO.File]::ReadAllText($manifest) | Should -BeExactly $changed
            [IO.File]::WriteAllText($manifest, $original)
            & $script:upgrade $source v0.1.0 v0.2.0 -Apply
            [IO.File]::ReadAllText($manifest) | Should -BeExactly ($original.Replace('@0.1.0', '@0.2.0'))
            foreach ($path in $environment, $report) {
                [IO.File]::ReadAllText($path) | Should -BeExactly 'local state'
            }
            Test-Path .git | Should -BeFalse
            Test-Path .github/workflows/release-only.yml | Should -BeFalse
        } finally { Pop-Location }
    }

    It 'scaffolds optional CLI and workspace files without changing the default template' {
        $cli = Join-Path $TestDrive cli
        & "$root/tooling/New-AzdSolution.ps1" -Name azd-cli -Destination $cli -CliOnly -SharedWorkspace
        Test-Path "$cli/azd-gui.json" | Should -BeFalse
        Test-Path "$cli/SECURITY.md" | Should -BeTrue
        Test-Path "$cli/scripts/Select-SharedWorkspace.ps1" | Should -BeTrue
        Test-Path "$source/azd-gui.json" | Should -BeTrue
        Test-Path "$source/scripts/Select-SharedWorkspace.ps1" | Should -BeFalse
    }

}

Describe 'Local workspace selection' {
    BeforeAll {
        $root = Split-Path $PSScriptRoot
        $workspaceProject = Join-Path $TestDrive 'workspace consumer'
        & "$root/tooling/New-AzdSolution.ps1" -Name azd-sample -Destination $workspaceProject -SharedWorkspace
        $script:picker = Join-Path $workspaceProject 'scripts/Select-SharedWorkspace.ps1'
        $subscriptionId = '12345678-1234-1234-1234-123456789012'
        $workspaceId = "/subscriptions/$subscriptionId/resourceGroups/shared/providers/Microsoft.OperationalInsights/workspaces/logs"
        function azd {
            if ($args[0] -ne '-C' -or $args[1] -ne $workspaceProject) { throw 'Wrong project root.' }
            $global:LASTEXITCODE = 0
            if ($args[3] -eq 'set') { $mockState.saved = $args; return }
            if ($args[4] -eq 'AZURE_SUBSCRIPTION_ID') { return $subscriptionId }
            return 'deployment'
        }
        function az {
            $global:LASTEXITCODE = 0
            if ($args[0] -eq 'group') { return @{environment=$mockState.owner} | ConvertTo-Json }
            @{id=$workspaceId;location='westus';state='Succeeded'} | ConvertTo-Json
        }
        Push-Location $TestDrive
    }
    AfterAll { Pop-Location }
    BeforeEach {
        $LASTEXITCODE = 0
        $script:mockState = @{saved=$null;owner=$null}
    }
    It 'rejects missing, foreign and application-owned workspaces' {
        { & $script:picker dev -Apply } | Should -Throw '*explicit*'
        { & $script:picker dev ($workspaceId.Replace('12345678','98765432')) -Apply } | Should -Throw '*subscription*'
        { & $script:picker dev ($workspaceId.Replace('shared','deployment')) -Apply } | Should -Throw '*deployment group*'
        $mockState.owner = 'another-app'
        { & $script:picker dev $workspaceId -Apply } | Should -Throw '*teardown*'
        $mockState.saved | Should -BeNullOrEmpty
    }
    It 'previews and saves the pair together for <template>' -ForEach @(
        @{template='azd-pim';key='AZD_PIM_SENTINEL_WORKSPACE'}
        @{template='azd-risk-based-ca';key='AZD_CA_LOG_ANALYTICS_WORKSPACE'}
    ) {
        Set-Content (Join-Path $workspaceProject azure.yaml) "name: $template"
        (& $script:picker 'dev.v1(test)' $workspaceId).location | Should -Be 'westus'
        $mockState.saved | Should -BeNullOrEmpty
        & $script:picker 'dev.v1(test)' $workspaceId -Apply
        $mockState.saved | Should -Contain 'dev.v1(test)'
        $mockState.saved | Should -Contain "${key}_RESOURCE_ID=$workspaceId"
        $mockState.saved | Should -Contain "${key}_LOCATION=westus"
    }

    It 'accepts an explicit prefix for a new solution and rejects path-only environment names' {
        Set-Content (Join-Path $workspaceProject azure.yaml) 'name: azd-sample'
        foreach ($invalid in '.', '..', '...') {
            { & $script:picker $invalid $workspaceId } | Should -Throw '*valid azd environment name*'
        }
        { & $script:picker dev $workspaceId -Apply } | Should -Throw '*variable prefix*'
        & $script:picker 'pilot.v1(test)' $workspaceId -VariablePrefix AZD_SAMPLE_WORKSPACE -Apply
        $mockState.saved | Should -Contain "AZD_SAMPLE_WORKSPACE_RESOURCE_ID=$workspaceId"
        $mockState.saved | Should -Contain 'AZD_SAMPLE_WORKSPACE_LOCATION=westus'
    }

}

Describe 'Standalone solution helper synchronization' {
    BeforeAll {
        $source = Join-Path $TestDrive reference
        $sourceHelpers = Join-Path $source 'tooling/solution'
        New-Item -ItemType Directory -Path $sourceHelpers -Force | Out-Null
        $sync = Join-Path $source 'tooling/Sync-AzdSolutionHelpers.ps1'
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot '../tooling/Sync-AzdSolutionHelpers.ps1') -Destination $sync
        $old = "old helper`n"
        $new = "updated helper`n"
        $script:upgradePath = 'scripts/Update-Solution.ps1'
        $script:noticePath = '.github/scripts/solution_release.py'
        $script:selectorPath = 'scripts/Select-SharedWorkspace.ps1'
        [IO.File]::WriteAllText((Join-Path $source '.gitattributes'), "* -text`n")
        git init -q $source
        foreach ($name in 'Update-Solution.ps1', 'Select-SharedWorkspace.ps1', 'solution_release.py') {
            [IO.File]::WriteAllText((Join-Path $sourceHelpers $name), $old)
        }
        git -C $source add .
        git -C $source -c user.name=Test -c user.email=test@example.invalid -c commit.gpgsign=false commit -qm initial
        foreach ($name in 'Update-Solution.ps1', 'Select-SharedWorkspace.ps1', 'solution_release.py') {
            [IO.File]::WriteAllText((Join-Path $sourceHelpers $name), $new)
        }
        git -C $source add .
        git -C $source -c user.name=Test -c user.email=test@example.invalid -c commit.gpgsign=false commit -qm current
    }

    BeforeEach {
        $checkout = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        git init -q $checkout
        [IO.File]::WriteAllText((Join-Path $checkout '.gitattributes'), "* -text`n")
        foreach ($file in $script:upgradePath, $script:noticePath, $script:selectorPath, '.azure/pilot/.env') {
            $path = Join-Path $checkout $file
            New-Item -ItemType Directory -Path (Split-Path -Parent $path) -Force | Out-Null
            $content = switch ($file) {
                $script:selectorPath { "solution-specific workspace selector`n" }
                '.azure/pilot/.env' { "synthetic local state`n" }
                default { $old }
            }
            [IO.File]::WriteAllText($path, $content)
        }
        git -C $checkout add -- .gitattributes scripts .github
        git -C $checkout -c user.name=Test -c user.email=test@example.invalid -c commit.gpgsign=false commit -qm adopted
    }

    It 'previews known historical copies and updates both supported paths without changing the variant or index' {
        $upgrade = Join-Path $checkout $script:upgradePath
        [IO.File]::WriteAllText($upgrade, $old.Replace("`n", "`r`n"))
        $preview = @(& $sync -TargetPath $checkout)
        ($preview | Where-Object state -eq 'outdated').path | Should -Be @($script:upgradePath, $script:noticePath)
        ($preview | Where-Object state -eq 'diverged').path | Should -Be $script:selectorPath
        [IO.File]::ReadAllText($upgrade) | Should -BeExactly ($old.Replace("`n", "`r`n"))
        $applied = @(& $sync -TargetPath $checkout -Apply)
        ($applied | Where-Object state -eq 'updated').path | Should -Be @($script:upgradePath, $script:noticePath)
        [IO.File]::ReadAllText($upgrade) | Should -BeExactly ($new.Replace("`n", "`r`n"))
        [IO.File]::ReadAllText((Join-Path $checkout $script:noticePath)) | Should -BeExactly $new
        [IO.File]::ReadAllText((Join-Path $checkout $script:selectorPath)) | Should -BeExactly "solution-specific workspace selector`n"
        [IO.File]::ReadAllText((Join-Path $checkout '.azure/pilot/.env')) | Should -BeExactly "synthetic local state`n"
        @(git -C $checkout diff --cached --name-only).Count | Should -Be 0
        Test-Path (Join-Path $checkout 'scripts/solution_release.py') | Should -BeFalse
    }

    It 'does not restore a missing helper or overwrite staged, unstaged, or untracked replacements' {
        $upgrade = Join-Path $checkout $script:upgradePath
        $notice = Join-Path $checkout $script:noticePath
        $untracked = Join-Path $checkout 'scripts/solution_release.py'
        [IO.File]::WriteAllText($upgrade, "modified helper`n")
        git -C $checkout add -- $script:upgradePath
        [IO.File]::WriteAllText($upgrade, $old)
        Remove-Item -LiteralPath $notice
        [IO.File]::WriteAllText($untracked, "untracked copy`n")
        $results = @(& $sync -TargetPath $checkout -Apply)
        ($results | Where-Object path -eq $script:upgradePath).state | Should -Be 'modified'
        ($results | Where-Object path -eq $script:noticePath).state | Should -Be 'missing'
        ($results | Where-Object path -eq 'scripts/solution_release.py').state | Should -Be 'untracked'
        git -C $checkout show ":$script:upgradePath" | Should -Be 'modified helper'
        Test-Path -LiteralPath $notice | Should -BeFalse
        [IO.File]::ReadAllText($untracked) | Should -BeExactly "untracked copy`n"
        git -C $checkout reset -q HEAD -- $script:upgradePath
        [IO.File]::WriteAllText($upgrade, "unstaged helper`n")
        (@(& $sync -TargetPath $checkout -Apply) | Where-Object path -eq $script:upgradePath).state | Should -Be 'modified'
    }
}
