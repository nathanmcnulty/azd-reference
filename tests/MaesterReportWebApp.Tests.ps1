BeforeAll {
    $fixture = Join-Path $PSScriptRoot 'fixtures/bicep/maester-report-webapp/viewer.bicep'
    $path = Join-Path $TestDrive 'report.json'
    & az bicep build --file $fixture --outfile $path
    if ($LASTEXITCODE) { throw 'Maester report web app compilation failed.' }
    $wrapper = Get-Content $path -Raw | ConvertFrom-Json -AsHashtable -Depth 100
    $deployment = $wrapper.resources[0].properties
    $template = $deployment.template
    $sites = @($template.resources | Where-Object type -eq 'Microsoft.Web/sites')
}

Describe 'Maester report App Service contract' {
    It 'uses the managed Node 26 stack and serves static reports on the assigned port in the foreground' {
        $sites.Count | Should -Be 1
        $sites[0].kind | Should -BeExactly 'app,linux'
        $config = $sites[0].properties.siteConfig
        $config.linuxFxVersion | Should -BeExactly 'NODE|26'
        $config.appCommandLine | Should -BeExactly 'pm2 serve /home/site/wwwroot "$PORT" --no-daemon --spa'
        ($config.appSettings | Where-Object name -eq 'DASHBOARD_BLOB_PATH').value | Should -BeExactly 'latest/latest.html'
        ($config.appSettings | Where-Object name -eq 'STORAGE_ACCOUNT_NAME').value | Should -BeExactly "[parameters('storageAccountName')]"
    }

    It 'passes B1 through to the Linux plan without changing the default SKU' {
        $deployment.parameters.webAppSkuName.value | Should -BeExactly 'B1'
        $template.parameters.webAppSkuName.defaultValue | Should -BeExactly 'F1'
        $plans = @($template.resources | Where-Object type -eq 'Microsoft.Web/serverfarms')
        $plans.Count | Should -Be 1
        $plans[0].properties.reserved | Should -BeTrue
        $plans[0].sku.name | Should -BeExactly "[parameters('webAppSkuName')]"
    }

    It 'retains HTTPS, disabled publishing credentials and conditional publisher and lock resources' {
        $sites[0].properties.httpsOnly | Should -BeTrue
        $sites[0].properties.siteConfig.ftpsState | Should -BeExactly 'Disabled'
        $policies = @($template.resources | Where-Object type -eq 'Microsoft.Web/sites/basicPublishingCredentialsPolicies')
        $policies.Count | Should -Be 2
        foreach ($policy in $policies) { $policy.properties.allow | Should -BeExactly $false }
        $role = $template.resources | Where-Object type -eq 'Microsoft.Authorization/roleAssignments'
        $role.condition | Should -BeExactly "[not(empty(parameters('publisherPrincipalId')))]"
        $role.scope | Should -BeExactly "[resourceId('Microsoft.Web/sites', parameters('webAppName'))]"
        $lock = $template.resources | Where-Object type -eq 'Microsoft.Authorization/locks'
        $lock.condition | Should -BeExactly "[parameters('enableResourceLocks')]"
        $lock.properties.level | Should -BeExactly 'CanNotDelete'
    }
}
