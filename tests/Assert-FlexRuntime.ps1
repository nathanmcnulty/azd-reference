# Shared by the migration fixture and both consumer-shaped wrappers.
[CmdletBinding()]
param([Parameter(Mandatory)] $Template)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$plans = @($Template.resources | Where-Object type -eq 'Microsoft.Web/serverfarms')
$sites = @($Template.resources | Where-Object type -eq 'Microsoft.Web/sites')
if ($plans.Count -ne 1 -or $sites.Count -ne 1) {
    throw 'Expected one Flex plan and one Function App.'
}

$plan = $plans[0]
$site = $sites[0]
$planId = "[resourceId('Microsoft.Web/serverfarms', parameters('functionPlanName'))]"
if (![object]::Equals($plan.name, "[parameters('functionPlanName')]") -or
    ![object]::Equals($plan.sku.name, 'FC1') -or
    ![object]::Equals($plan.sku.tier, 'FlexConsumption') -or
    ![object]::Equals($plan.properties.reserved, $true) -or
    ![object]::Equals($site.kind, 'functionapp,linux') -or
    ![object]::Equals($site.properties.serverFarmId, $planId)) {
    throw 'Expected the Linux Function App to use the supplied FC1 Flex plan.'
}

$runtime = $site.properties.functionAppConfig.runtime
if (![object]::Equals($runtime.name, 'node') -or ![object]::Equals($runtime.version, '26')) {
    throw 'Expected the managed Node.js 26 runtime major as a string.'
}
