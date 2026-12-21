BeforeAll {
    $source = Join-Path $PSScriptRoot '../components/bicep/security-automation-host/security-automation-host.bicep'
    Copy-Item -LiteralPath $source -Destination $TestDrive

    function Get-HostOptionSnapshot {
        param([string] $Mode, [string] $Options)
        $parameterPath = Join-Path $TestDrive "$Mode.bicepparam"
        @"
using './security-automation-host.bicep'
param computeMode = '$Mode'
param resourceToken = 'snapshotworker'
param solutionName = 'snapshot-worker'
$Options
"@ | Set-Content -LiteralPath $parameterPath
        & az bicep snapshot --file $parameterPath --subscription-id 00000000-0000-4000-8000-000000000001 `
            --tenant-id 00000000-0000-4000-8000-000000000002 --resource-group offline-testing --location eastus | Out-Null
        if ($LASTEXITCODE) { throw "Local security host snapshot failed for $Mode." }
        Get-Content -LiteralPath (Join-Path $TestDrive "$Mode.snapshot.json") -Raw | ConvertFrom-Json -AsHashtable -Depth 100
    }

    $packageHash = 'a' * 64
    $script:automationOptionParameters = @"
param scheduleEnabled = true
param bundleSha256 = '$packageHash'
param bundleBlob = '$packageHash.zip'
param automationRunbookName = 'Invoke-SnapshotWorker'
param automationRuntimeName = 'WorkerPowerShell76'
param automationScheduleName = 'SnapshotWorkerHourly'
param automationScheduleExpiryTime = '2030-01-01T00:15:00Z'
param automationRunbookDescription = 'Fixture worker description'
param scheduleIntervalHours = 1
param workerJobParameters = {
  ScopeLabel: 'fixture'
  Limit: 5
  sToRaGeAcCoUnT: 'wrong-account'
  bUnDlEbLoB: 'wrong.zip'
  bUnDlEsHa256: 'wrong-hash'
}
param blobVersioningEnabled = true
"@
}
Describe 'Offline security host option composition' {
    It 'binds custom Automation names and preserves exact package parameters' {
        $snapshot = Get-HostOptionSnapshot -Mode automation -Options $script:automationOptionParameters
        $runbook = $snapshot.predictedResources | Where-Object type -eq 'Microsoft.Automation/automationAccounts/runbooks'
        $runtime = $snapshot.predictedResources | Where-Object type -eq 'Microsoft.Automation/automationAccounts/runtimeEnvironments'
        $schedule = $snapshot.predictedResources | Where-Object type -eq 'Microsoft.Automation/automationAccounts/schedules'
        $job = $snapshot.predictedResources | Where-Object type -eq 'Microsoft.Automation/automationAccounts/jobSchedules'
        $blobs = $snapshot.predictedResources | Where-Object type -eq 'Microsoft.Storage/storageAccounts/blobServices'

        $runbook.properties.runtimeEnvironment | Should -BeExactly 'WorkerPowerShell76'
        $runbook.properties.description | Should -BeExactly 'Fixture worker description'
        $schedule.properties.interval | Should -Be 1
        $schedule.properties.expiryTime | Should -Not -BeNullOrEmpty
        ([datetimeoffset]$schedule.properties.expiryTime) | Should -Be ([datetimeoffset]'2030-01-01T00:15:00Z')
        $job.properties.runbook.name | Should -BeExactly 'Invoke-SnapshotWorker'
        $job.properties.schedule.name | Should -BeExactly 'SnapshotWorkerHourly'
        $job.properties.parameters.Count | Should -Be 5
        $job.properties.parameters.ScopeLabel | Should -BeExactly 'fixture'
        $job.properties.parameters.Limit | Should -BeExactly '5'
        $job.properties.parameters.StorageAccount | Should -BeExactly 'stsnapshotworker'
        $job.properties.parameters.BundleBlob | Should -BeExactly "$packageHash.zip"
        $job.properties.parameters.BundleSha256 | Should -BeExactly $packageHash
        $blobs.properties.isVersioningEnabled | Should -BeTrue
        $runbook.id | Should -Match '/runbooks/Invoke-SnapshotWorker$'
        $runtime.id | Should -Match '/runtimeEnvironments/WorkerPowerShell76$'
        $schedule.id | Should -Match '/schedules/SnapshotWorkerHourly$'
    }

    It 'binds the custom Logic App recurrence and runbook without creating an Automation schedule' {
        $snapshot = Get-HostOptionSnapshot -Mode logic-app -Options $script:automationOptionParameters
        $workflow = $snapshot.predictedResources | Where-Object type -eq 'Microsoft.Logic/workflows'
        $workflow.properties.state | Should -BeExactly 'Enabled'
        $workflow.properties.definition.triggers.Every_six_hours.recurrence.interval | Should -Be 1
        $job = $workflow.properties.definition.actions.Start_review.inputs.body.properties
        $job.runbook.name | Should -BeExactly 'Invoke-SnapshotWorker'
        $job.parameters.Count | Should -Be 5
        $job.parameters.StorageAccount | Should -BeExactly 'stsnapshotworker'
        $job.parameters.BundleBlob | Should -BeExactly "$packageHash.zip"
        $job.parameters.BundleSha256 | Should -BeExactly $packageHash
        $job.parameters.ScopeLabel | Should -BeExactly 'fixture'
        @($snapshot.predictedResources | Where-Object type -eq 'Microsoft.Automation/automationAccounts/jobSchedules').Count | Should -Be 0
    }

    It 'keeps Function scheduler, storage, and platform settings under host control' {
        $snapshot = Get-HostOptionSnapshot -Mode function -Options @'
param blobVersioningEnabled = false
param workerAppSettings = {
  EAL_ENVIRONMENT_ID: 'fixture'
  azurewebjobs__SecurityReview__Disabled: 'false'
  'AzureWebJobs:SecurityReview:Disabled': 'false'
  aZureWebJobsStorage__credential: 'secret'
  AzureFunctionsWebHost__hostid: 'unreviewed'
  azureFunctionsJOBHOST__logging__logLevel__default: 'Trace'
  'AzureFunctionsJobHost:logging:logLevel:default': 'Trace'
  AzURE_FUNCTIONS_ENVIRONMENT: 'Development'
  WEBSITE_RUN_FROM_PACKAGE: 'unreviewed'
  SECURITy_SCHEDULE: 'unreviewed'
  applicationinsights_connection_string: 'unreviewed'
}
'@
        $site = $snapshot.predictedResources | Where-Object type -eq 'Microsoft.Web/sites'
        $settings = $site.properties.siteConfig.appSettings
        $settings.Count | Should -Be 7
        ($settings | Where-Object name -ceq 'EAL_ENVIRONMENT_ID').value | Should -BeExactly 'fixture'
        ($settings | Where-Object name -ceq 'AzureWebJobs.SecurityReview.Disabled').value | Should -BeExactly 'True'
        ($settings | Where-Object name -ceq 'AzureWebJobsStorage__credential').value | Should -BeExactly 'managedidentity'
        ($settings | Where-Object name -ceq 'APPLICATIONINSIGHTS_CONNECTION_STRING').value | Should -Match 'ConnectionString'

        $evidenceBlobs = $snapshot.predictedResources | Where-Object { $_.type -eq 'Microsoft.Storage/storageAccounts/blobServices' -and $_.name -eq 'stsnapshotworker/default' }
        $hostBlobs = $snapshot.predictedResources | Where-Object { $_.type -eq 'Microsoft.Storage/storageAccounts/blobServices' -and $_.name -eq 'stfsnapshotworker/default' }
        $evidenceBlobs.properties.Contains('isVersioningEnabled') | Should -BeTrue
        $evidenceBlobs.properties.isVersioningEnabled | Should -BeFalse
        $hostBlobs.properties.Contains('isVersioningEnabled') | Should -BeFalse
    }

    It 'keeps custom Automation scheduling gated when the package binding is wrong' {
        $snapshot = Get-HostOptionSnapshot -Mode automation -Options @"
param scheduleEnabled = true
param bundleSha256 = '$packageHash'
param bundleBlob = 'stale.zip'
param automationScheduleName = 'SnapshotWorkerHourly'
"@
        @($snapshot.predictedResources | Where-Object type -eq 'Microsoft.Automation/automationAccounts/schedules').Count | Should -Be 0
        $blobs = $snapshot.predictedResources | Where-Object type -eq 'Microsoft.Storage/storageAccounts/blobServices'
        $blobs.properties.Contains('isVersioningEnabled') | Should -BeFalse
    }
}
