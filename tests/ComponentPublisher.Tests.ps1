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
