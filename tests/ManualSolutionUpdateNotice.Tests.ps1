Describe 'Manual solution update notice command' {
    It 'checks all supported consumers and fails safely on invalid release inputs' {
        & python3 -B (Join-Path $PSScriptRoot 'manual_solution_update_notice.py')
        $LASTEXITCODE | Should -Be 0
    }
}
