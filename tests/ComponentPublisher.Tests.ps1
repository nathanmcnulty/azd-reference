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
