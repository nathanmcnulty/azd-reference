Describe 'Interactive component publisher' {
    It 'rejects <Field> before touching the repository' -ForEach @(
        @{ Field = 'Component'; Value = '../example' }
        @{ Field = 'Version'; Value = '1.0.01' }
        @{ Field = 'Version'; Value = '1.0.0-preview' }
        @{ Field = 'Commit'; Value = 'HEAD' }
        @{ Field = 'Commit'; Value = '1234567' }
    ) {
        $publisher = Join-Path $PSScriptRoot '../tooling/Publish-AzdComponentRelease.ps1'
        $invalid = @{ Component = 'example'; Version = '1.0.0'; Commit = 'a' * 40 }
        $invalid[$Field] = $Value
        { & $publisher @invalid } | Should -Throw -ExceptionType ([System.Management.Automation.ParameterBindingException])
    }
}

Describe 'Publisher GitHub CLI diagnostics' -Skip:(-not $IsLinux) {
    It 'stops before Git operations for <Scenario> and omits raw CLI output' -ForEach @(
        @{ Scenario = 'old'; Expected = '*gh attestation verify --help failed*Upgrade gh*' }
        @{ Scenario = 'flags'; Expected = '*lacks gh attestation verify --source-digest*' }
        @{ Scenario = 'login'; Expected = '*gh api user*exit 1*gh auth status*' }
    ) {
        $publisher = Join-Path $PSScriptRoot '../tooling/Publish-AzdComponentRelease.ps1'
        $bin = Join-Path $TestDrive 'gh'
        @'
#!/bin/sh
case "$1" in
  --version) echo "gh version fixture"; exit 0 ;;
  attestation)
    case "$FIXTURE" in
      old) echo 'unknown command sensitive-fixture' >&2; exit 1 ;;
      flags) echo '--source-ref'; exit 0 ;;
      login) echo '--source-ref --source-digest --signer-digest --signer-workflow --deny-self-hosted-runners --cert-oidc-issuer --predicate-type'; exit 0 ;;
    esac ;;
  api) echo 'sensitive-fixture HTTP 401' >&2; exit 1 ;;
esac
exit 2
'@ | Set-Content -LiteralPath $bin
        chmod +x $bin
        $oldPath = $env:PATH
        $oldFixture = $env:FIXTURE
        try {
            $env:PATH = "${TestDrive}:$oldPath"
            $env:FIXTURE = $Scenario
            $failure = { & $publisher -Component example -Version 1.0.0 -Commit ('a' * 40) } |
                Should -Throw -ExpectedMessage $Expected -PassThru
            $failure.Exception.Message | Should -Not -Match 'sensitive-fixture'
        } finally {
            $env:PATH = $oldPath
            $env:FIXTURE = $oldFixture
        }
    }
}

Describe 'Publisher governance under pwsh -File' -Skip:(-not $IsLinux) {
    It 'retains HTTP evidence when the native process exits nonzero' {
        $bin = Join-Path $TestDrive 'gh'
        @'
#!/bin/sh
printf 'HTTP/2.0 404 Not Found\n\n{"message":"Branch not protected"}\n'
exit 1
'@ | Set-Content -LiteralPath $bin
        chmod +x $bin
        $probe = Join-Path $TestDrive 'probe.ps1'
        @'
param($ModulePath)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$env:PATH = $PSScriptRoot
& {
    $PSNativeCommandUseErrorActionPreference = $false
    Import-Module $ModulePath
    Get-AzdGitHubApiResult -Endpoint 'repos/owner/repo/branches/main/protection' | ConvertTo-Json
}
'@ | Set-Content -LiteralPath $probe
        $modulePath = Join-Path $PSScriptRoot '../tooling/Azd.GitHubGovernance.psm1'
        $result = pwsh -NoProfile -File $probe $modulePath | ConvertFrom-Json
        $LASTEXITCODE | Should -Be 0
        $result.successful | Should -BeFalse
        $result.statusCode | Should -Be 404
        $result.data.message | Should -Be 'Branch not protected'
    }
}

Describe 'Release tag governance with a non-admin reader' -Skip:(-not $IsLinux) {
    It 'checks only tag ruleset evidence for <Scenario>' -ForEach @(
        @{ Scenario = 'protected'; Expected = 'current' }
        @{ Scenario = 'unavailable'; Expected = 'findings' }
        @{ Scenario = 'empty'; Expected = 'findings' }
        @{ Scenario = 'bad-json'; Expected = 'findings' }
        @{ Scenario = 'denied'; Expected = 'findings' }
        @{ Scenario = 'inactive'; Expected = 'findings' }
        @{ Scenario = 'wrong-case'; Expected = 'findings' }
        @{ Scenario = 'excluded'; Expected = 'findings' }
        @{ Scenario = 'allow-update'; Expected = 'findings' }
        @{ Scenario = 'allow-delete'; Expected = 'findings' }
    ) {
        $bin = Join-Path $TestDrive 'gh'
        @'
#!/bin/sh
echo "$5" >> "$CALLS"
case "$5" in
  repos/nathanmcnulty/azd-reference/rulesets)
    if [ "$FIXTURE" = unavailable ]; then exit 1; fi
    if [ "$FIXTURE" = empty ]; then printf 'HTTP/2.0 200 OK\n\n[]\n'; exit 0; fi
    if [ "$FIXTURE" = bad-json ]; then printf 'HTTP/2.0 200 OK\n\n{\n'; exit 0; fi
    printf 'HTTP/2.0 200 OK\n\n[{"id":123}]\n' ;;
  repos/nathanmcnulty/azd-reference/rulesets/123)
    if [ "$FIXTURE" = denied ]; then printf 'HTTP/2.0 403 Forbidden\n\n{}\n'; exit 1; fi
    printf 'HTTP/2.0 200 OK\n\n%s\n' "$RULE" ;;
  *) exit 1 ;;
esac
'@ | Set-Content -LiteralPath $bin
        chmod +x $bin
        $rule = @{
            enforcement = 'active'
            target = 'tag'
            conditions = @{ ref_name = @{ include = @('refs/tags/component/**/*'); exclude = @() } }
            rules = @(@{ type = 'deletion' }, @{ type = 'update' })
        }
        switch ($Scenario) {
            'inactive' { $rule.enforcement = 'disabled' }
            'wrong-case' { $rule.conditions.ref_name.include = @('refs/tags/Component/**/*') }
            'excluded' { $rule.conditions.ref_name.exclude = @('refs/tags/component/example/*') }
            'allow-update' { $rule.rules = @(@{ type = 'deletion' }) }
            'allow-delete' { $rule.rules = @(@{ type = 'update' }) }
        }
        $saved = @{}
        foreach ($name in 'PATH','RULE','CALLS','FIXTURE') { $saved[$name] = [Environment]::GetEnvironmentVariable($name) }
        try {
            $env:PATH = $TestDrive
            $env:RULE = $rule | ConvertTo-Json -Depth 6 -Compress
            $env:CALLS = Join-Path $TestDrive "$Scenario.log"
            $env:FIXTURE = $Scenario
            $status = & "$PSScriptRoot/../tooling/Get-AzdGitHubGovernanceStatus.ps1" -Repository nathanmcnulty/azd-reference -ReleaseTagValidationOnly
            $status.scope | Should -Be 'releaseTags'
            $status.pattern | Should -BeExactly 'refs/tags/component/**/*'
            $status.state | Should -Be $Expected
            switch ($Scenario) {
                { $_ -in 'unavailable','bad-json' } { $status.findings | Should -Be 'releaseTagRulesetListUnavailable' }
                'denied' { $status.findings | Should -Be 'releaseTagRulesetDetailUnavailable' }
                { $_ -in 'empty','inactive','wrong-case' } { $status.findings | Should -Be 'releaseTagRulesetMissing' }
            }
            foreach ($endpoint in Get-Content $env:CALLS) {
                $endpoint | Should -Match '^repos/nathanmcnulty/azd-reference/rulesets(/123)?$'
            }
        } finally {
            foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
        }
    }
}
