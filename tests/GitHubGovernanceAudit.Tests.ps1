Describe 'GitHub governance audit workflow' {
    BeforeAll {
        $script:repoRoot = Split-Path $PSScriptRoot -Parent
        $script:workflow = Get-Content -LiteralPath (Join-Path $script:repoRoot '.github/workflows/github-governance-audit.yml') -Raw
        $script:standard = Get-Content -LiteralPath (Join-Path $script:repoRoot 'standards/github-governance.md') -Raw
        $script:runbook = Get-Content -LiteralPath (Join-Path $script:repoRoot 'docs/github-governance-audit.md') -Raw
        $preflight = [regex]::Match($script:workflow, '(?ms)^      - name: Check governance App configuration\r?\n(?<step>.*?)(?=^      - name:)')
        $script:preflightStep = $preflight.Groups['step'].Value
        $script:preflightScript = [scriptblock]::Create(($script:preflightStep -split '(?m)^        run: \|\r?\n', 2)[1])
    }

    It 'uses the current SHA-pinned GitHub App token action instead of a PAT' {
        $script:workflow | Should -Match '(?m)^\s+uses: actions/create-github-app-token@f418cff399f7aef4c2f0ad47e25ca7a6abbdd6fc # v3\.4\.0$'
        $script:workflow | Should -Match 'client-id: \$\{\{ vars\.AZD_GOVERNANCE_APP_CLIENT_ID \}\}'
        $script:workflow | Should -Match 'private-key: \$\{\{ secrets\.AZD_GOVERNANCE_APP_PRIVATE_KEY \}\}'
        $script:workflow | Should -Not -Match 'AZD_GOVERNANCE_READ_TOKEN'
        $script:standard | Should -Match 'dedicated personal-account GitHub\s+App'
    }

    It 'keeps scheduled and manual runs on the guarded job without bypassing failures' {
        $script:workflow | Should -Match "(?m)^on:\r?\n  schedule:\r?\n    - cron: '29 14 \* \* 1'\r?\n  workflow_dispatch:\r?$"
        $script:workflow | Should -Match '(?m)^permissions:\r?\n  contents: read\r?$'
        $script:workflow | Should -Not -Match '(?m)^\s*continue-on-error:'
        $script:workflow | Should -Match '(?ms)steps:\s+- name: Check governance App configuration\r?\n.*?id: governance-token'
        $script:workflow | Should -Match '(?m)^      - name: Mint a registry-scoped, read-only GitHub App token\r?\n        id: governance-token\r?\n        uses:'
        $script:workflow | Should -Match '(?m)^      - name: Audit repository settings and public registry coverage\r?\n        id: governance-audit\r?\n        env:'
        $script:workflow | Should -Match "Where-Object state -ne 'current'"
        $script:workflow | Should -Match 'throw "GitHub governance drift was found'
    }

    It 'gives preflight only presence flags and uploads reports only after an audit attempt' {
        $script:preflightStep | Should -Match "(?m)^        env:\r?\n          HAS_APP_CLIENT_ID: \$\{\{ vars\.AZD_GOVERNANCE_APP_CLIENT_ID != '' \}\}\r?\n          HAS_APP_PRIVATE_KEY: \$\{\{ secrets\.AZD_GOVERNANCE_APP_PRIVATE_KEY != '' \}\}\r?\n        run: \|"
        [regex]::Matches($script:preflightStep, '\$\{\{').Count | Should -Be 2
        $script:workflow | Should -Match "(?m)^      - name: Upload the governance report\r?\n        if: \$\{\{ !cancelled\(\) && \(steps\.governance-audit\.outcome == 'success' \|\| steps\.governance-audit\.outcome == 'failure'\) \}\}"
    }

    It 'classifies preflight with Client ID present=<ClientId> and key present=<PrivateKey>' -ForEach @(
        @{ ClientId = 'false'; PrivateKey = 'true'; Missing = 'repository variable AZD_GOVERNANCE_APP_CLIENT_ID' }
        @{ ClientId = 'true'; PrivateKey = 'false'; Missing = 'environment secret AZD_GOVERNANCE_APP_PRIVATE_KEY' }
        @{ ClientId = 'false'; PrivateKey = 'false'; Missing = 'repository variable AZD_GOVERNANCE_APP_CLIENT_ID, environment secret AZD_GOVERNANCE_APP_PRIVATE_KEY' }
        @{ ClientId = 'true'; PrivateKey = 'true'; Missing = $null }
    ) {
        $originalClientId = $env:HAS_APP_CLIENT_ID
        $originalPrivateKey = $env:HAS_APP_PRIVATE_KEY
        try {
            $env:HAS_APP_CLIENT_ID = $ClientId
            $env:HAS_APP_PRIVATE_KEY = $PrivateKey
            if ($Missing) {
                { & $script:preflightScript } | Should -Throw "Governance audit blocked by missing App configuration: $Missing. See docs/github-governance-audit.md."
            }
            else {
                @(& $script:preflightScript *>&1).Count | Should -Be 0
            }
        }
        finally {
            $env:HAS_APP_CLIENT_ID = $originalClientId
            $env:HAS_APP_PRIVATE_KEY = $originalPrivateKey
        }
    }

    It 'limits the short-lived token to registered repositories and read permissions' {
        $script:workflow | Should -Match 'repositories: \$\{\{ steps\.repository-scope\.outputs\.names \}\}'
        $script:workflow | Should -Match 'permission-administration: read'
        $script:workflow | Should -Match 'permission-contents: read'
        $script:workflow | Should -Match 'GH_TOKEN: \$\{\{ steps\.governance-token\.outputs\.token \}\}'
        $script:workflow | Should -Match "if: github\.ref == 'refs/heads/main'"
        $script:workflow | Should -Match 'environment: github-governance-audit'
    }

    It 'documents the selected-repository installation and private-key lifecycle' {
        $script:runbook | Should -Match 'Use \*\*Only select repositories\*\*'
        $script:runbook | Should -Match 'audit token remains limited'
        $script:runbook | Should -Match 'Environment secret `AZD_GOVERNANCE_APP_PRIVATE_KEY`'
        $script:runbook | Should -Match 'restricted to the `main` branch'
        $script:runbook | Should -Match 'rotate it deliberately'
        $script:runbook | Should -Match 'never put it in workflow output or repository files'
    }
}
