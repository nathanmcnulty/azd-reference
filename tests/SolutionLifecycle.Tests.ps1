Describe 'Independent solution maintenance' {
    BeforeAll {
        $root = Split-Path $PSScriptRoot
        $source = Join-Path $TestDrive source
        $project = Join-Path $TestDrive project
        $script:upgrade = Join-Path $root 'tooling/solution/Update-Solution.ps1'
        & "$root/tooling/New-AzdSolution.ps1" -Name azd-sample -Destination $source
        $PSNativeCommandUseErrorActionPreference = $true
        git init -q $source
        git -C $source config user.name Test
        git -C $source config user.email test@example.invalid
        git -C $source add .
        git -C $source -c commit.gpgsign=false commit -qm initial
        git -C $source tag --no-sign v0.1.0
        git clone -q $source $project
        (Get-Content "$source/azure.yaml" -Raw).Replace('@0.1.0','@0.2.0') | Set-Content -NoNewline "$source/azure.yaml"
        Set-Content "$source/CHANGELOG.md" 'Release'
        git -C $source add .
        git -C $source -c commit.gpgsign=false commit -qm upgrade
        git -C $source tag --no-sign v0.2.0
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
}

Describe 'Local workspace selection' {
    BeforeAll {
        $script:picker = Join-Path (Split-Path $PSScriptRoot) 'tooling/solution/Select-SharedWorkspace.ps1'
        $subscriptionId = '12345678-1234-1234-1234-123456789012'
        $workspaceId = "/subscriptions/$subscriptionId/resourceGroups/shared/providers/Microsoft.OperationalInsights/workspaces/logs"
        function azd {
            if ($args[1] -eq 'set') { $mockState.saved = $args; return }
            if ($args[2] -eq 'AZURE_SUBSCRIPTION_ID') { return $subscriptionId }
            return 'deployment'
        }
        function az {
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
        Set-Content azure.yaml "name: $template"
        (& $script:picker dev $workspaceId).location | Should -Be 'westus'
        $mockState.saved | Should -BeNullOrEmpty
        & $script:picker dev $workspaceId -Apply
        $mockState.saved | Should -Contain "${key}_RESOURCE_ID=$workspaceId"
        $mockState.saved | Should -Contain "${key}_LOCATION=westus"
    }
}
