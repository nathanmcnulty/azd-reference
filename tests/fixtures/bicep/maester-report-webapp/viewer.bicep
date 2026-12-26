// Compile the optional viewer as a B1 consumer without a deployment.
module viewer '../../../../components/bicep/maester-report-webapp/maester-report-webapp.bicep' = {
  name: 'maester-report-webapp'
  params: {
    location: resourceGroup().location
    environmentName: 'fixture'
    solutionName: 'maester'
    appServicePlanName: 'fixture-plan'
    webAppName: 'fixture-web'
    storageAccountName: 'fixturestorage'
    webAppSkuName: 'B1'
  }
}

output webAppName string = viewer.outputs.webAppName
output webAppDefaultHostName string = viewer.outputs.webAppDefaultHostName
output webAppResourceId string = viewer.outputs.webAppResourceId
