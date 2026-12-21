Describe 'Maester Azure DevOps cleanup' {
  BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    $cleanupPath = Join-Path $repoRoot 'components/powershell/maester-azd-hooks/Maester-PreDownCleanup.psm1'
    $cleanup = Get-Content -LiteralPath $cleanupPath -Raw
  }

  It 'reissues service-connection deletion while Azure DevOps state converges' {
    $cleanup | Should -Match '\$maxDeleteAttempts\s*=\s*6'
    $cleanup | Should -Match '\$retryDelaySeconds\s*=\s*5'
    $cleanup | Should -Match '(?s)for \(\$attempt = 1; \$attempt -le \$maxDeleteAttempts; \$attempt\+\+\).*?Invoke-AdoRest.*?-Method DELETE.*?Invoke-AdoRest.*?-Method GET'
    $cleanup | Should -Match 'Reissue DELETE'
  }

  It 'supports subscription-scoped Azure CLI access tokens' {
    $helpersPath = Join-Path $repoRoot 'components/powershell/maester-azd-hooks/Maester-SetupHelpers.psm1'
    $helpers = Get-Content -LiteralPath $helpersPath -Raw

    $helpers | Should -Match '\[string\]\$SubscriptionId'
    $helpers | Should -Match 'tokenArgs\s*\+=\s*@\(.+--subscription.+\$SubscriptionId'
    $helpers | Should -Match '(?s)if \([^\r\n]*SubscriptionId[^\r\n]*\).*?--subscription.*?elseif \([^\r\n]*TenantId[^\r\n]*\).*?--tenant'
  }
}

Describe 'Legacy Azure DevOps pipeline ownership in predown' {
  BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../components/powershell/maester-azd-hooks/Maester-PreDownCleanup.psm1') -Force
  }
  AfterAll { Remove-Module Maester-PreDownCleanup -Force -ErrorAction SilentlyContinue }
  BeforeEach {
    $script:adoValues = @{
      AZURE_SUBSCRIPTION_ID='11111111-1111-4111-8111-111111111111'
      AZDO_ORGANIZATION='fixture'; AZDO_PROJECT='selected project'
      AZDO_PROJECT_ID='22222222-2222-4222-8222-222222222222'
      AZDO_PIPELINE_NAME='Maester'; AZDO_PIPELINE_ID='42'; AZDO_PIPELINE_CREATED='true'
      AZDO_PIPELINE_REPOSITORY_ID='33333333-3333-4333-8333-333333333333'
      AZDO_PIPELINE_YAML_PATH='/pipelines/maester.yml'
    }
    $script:adoDefinition = [pscustomobject]@{
      name='Maester'; id=42; project=[pscustomobject]@{id=$adoValues.AZDO_PROJECT_ID}
      repository=[pscustomobject]@{id=$adoValues.AZDO_PIPELINE_REPOSITORY_ID}
      process=[pscustomobject]@{yamlFilename=$adoValues.AZDO_PIPELINE_YAML_PATH}
    }
    $script:adoProjectId = $adoValues.AZDO_PROJECT_ID
    Mock Get-AzdEnvironmentValues -ModuleName Maester-PreDownCleanup { $script:adoValues }
    Mock az -ModuleName Maester-PreDownCleanup { $global:LASTEXITCODE=0 }
    Mock Invoke-AdoRest -ModuleName Maester-PreDownCleanup {
      if ($Method -ceq 'DELETE') { return }
      if ($Uri -like '*/_apis/projects/*') { return [pscustomobject]@{id=$script:adoProjectId} }
      if ($Uri -like '*/_apis/pipelines?*') { return [pscustomobject]@{value=@($script:adoDefinition)} }
      if ($Uri -like '*/_apis/build/definitions/42?*') { return $script:adoDefinition }
      throw 'Unexpected provider call.'
    }
  }

  It 'preserves an adopted or legacy definition without looking it up: <Receipt>' -ForEach @(
    @{Receipt='adopted'; Flag='false'; Id='42'}
    @{Receipt='legacy with numeric ID'; Flag=''; Id='42'}
    @{Receipt='legacy with name only'; Flag=''; Id=''}
    @{Receipt='malformed flag'; Flag='TRUE'; Id='42'}
  ) {
    $adoValues.AZDO_PIPELINE_CREATED=$Flag
    $adoValues.AZDO_PIPELINE_ID=$Id
    Invoke-MaesterAzureDevOpsPreDownCleanup
    Should -Invoke Invoke-AdoRest -ModuleName Maester-PreDownCleanup -Times 0 -Exactly -ParameterFilter {
      $Method -cne 'GET' -or $Uri -like '*definitions*' -or $Uri -like '*/_apis/pipelines?*'
    }
  }

  It 'preserves a same-name definition on <Mismatch>' -ForEach @(
    @{Mismatch='foreign repository'}
    @{Mismatch='changed YAML case'}
    @{Mismatch='foreign definition ID'}
    @{Mismatch='foreign definition project'}
    @{Mismatch='foreign project lookup'}
    @{Mismatch='missing YAML receipt'}
    @{Mismatch='unsafe numeric ID'}
    @{Mismatch='provider denied exact read'}
  ) {
    switch ($Mismatch) {
      'foreign repository' { $adoDefinition.repository.id='44444444-4444-4444-8444-444444444444' }
      'changed YAML case' { $adoDefinition.process.yamlFilename='/pipelines/Maester.yml' }
      'foreign definition ID' { $adoDefinition.id=43 }
      'foreign definition project' { $adoDefinition.project.id='44444444-4444-4444-8444-444444444444' }
      'foreign project lookup' { $script:adoProjectId='44444444-4444-4444-8444-444444444444' }
      'missing YAML receipt' { $adoValues.Remove('AZDO_PIPELINE_YAML_PATH') }
      'unsafe numeric ID' { $adoValues.AZDO_PIPELINE_ID='2147483648' }
      'provider denied exact read' {
        Mock Invoke-AdoRest -ModuleName Maester-PreDownCleanup { throw 'HTTP 403 on definition read' } -ParameterFilter { $Uri -like '*/_apis/build/definitions/42?*' }
      }
    }
    { Invoke-MaesterAzureDevOpsPreDownCleanup } | Should -Throw
    Should -Invoke Invoke-AdoRest -ModuleName Maester-PreDownCleanup -Times 0 -Exactly -ParameterFilter { $Method -cne 'GET' }
  }

  It 'reads and deletes only the acknowledged exact definition without authorizing pipelines' {
    Invoke-MaesterAzureDevOpsPreDownCleanup
    $expectedUri='https://dev.azure.com/fixture/22222222-2222-4222-8222-222222222222/_apis/build/definitions/42?api-version=7.1'
    Should -Invoke Invoke-AdoRest -ModuleName Maester-PreDownCleanup -Times 1 -Exactly -ParameterFilter { $Method -ceq 'GET' -and $Uri -ceq $expectedUri -and $ExactResponse }
    Should -Invoke Invoke-AdoRest -ModuleName Maester-PreDownCleanup -Times 1 -Exactly -ParameterFilter { $Method -ceq 'DELETE' -and $Uri -ceq $expectedUri -and $ExactResponse }
    Should -Invoke Invoke-AdoRest -ModuleName Maester-PreDownCleanup -Times 0 -Exactly -ParameterFilter {
      $Method -ceq 'PATCH' -or $Uri -like '*pipelinePermissions*' -or $Uri -like '*/_apis/pipelines?*'
    }
  }
}

Describe 'Maester Web App security group wizard validation' {
  BeforeAll {
    $repoRoot = Split-Path $PSScriptRoot -Parent
    $wizardPath = Join-Path $repoRoot 'components/powershell/maester-azd-hooks/Maester-UpWizard.psm1'
    Import-Module $wizardPath -Force
  }

  AfterAll {
    Remove-Module Maester-UpWizard -Force -ErrorAction SilentlyContinue
  }

  It 'rejects a <case> cached group ID before any environment value is persisted' -TestCases @(
    @{ case = 'blank'; key = 'SECURITY_GROUP_OBJECT_ID'; value = '' }
    @{ case = 'malformed'; key = 'SECURITY_GROUP_OBJECT_ID'; value = 'not-a-guid' }
    @{ case = 'nil'; key = 'SECURITY_GROUP_OBJECT_ID'; value = '00000000-0000-0000-0000-000000000000' }
    @{ case = 'malformed legacy fallback'; key = 'EASY_AUTH_SECURITY_GROUP_OBJECT_ID'; value = 'not-a-guid' }
  ) {
    param($key, $value)

    InModuleScope Maester-UpWizard -Parameters @{ cachedKey = $key; cachedGroupId = $value } {
      Mock Test-InteractiveWizard { $false }
      Mock Get-AzdEnvironmentValues {
        $values = @{
          INCLUDE_WEB_APP = 'true'
          INCLUDE_EXCHANGE = 'false'
          INCLUDE_TEAMS = 'false'
          INCLUDE_AZURE = 'false'
        }
        $values[$cachedKey] = $cachedGroupId
        $values
      }
      Mock Set-AzdEnvValueStrict {}

      {
        Invoke-MaesterUpWizard `
          -SolutionName automation-account `
          -SubscriptionId '11111111-1111-4111-8111-111111111111'
      } | Should -Throw '*SECURITY_GROUP_OBJECT_ID must be a non-empty GUID when INCLUDE_WEB_APP=true*INCLUDE_WEB_APP=false*'

      Should -Invoke Set-AzdEnvValueStrict -Times 0 -Exactly
    }
  }

  It 'normalizes a valid cached group ID and persists it only after validation' {
    InModuleScope Maester-UpWizard {
      Mock Test-InteractiveWizard { $false }
      Mock Get-AzdEnvironmentValues {
        @{
          INCLUDE_WEB_APP = 'true'
          INCLUDE_EXCHANGE = 'false'
          INCLUDE_TEAMS = 'false'
          INCLUDE_AZURE = 'false'
          SECURITY_GROUP_OBJECT_ID = '{AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE}'
        }
      }
      Mock Set-AzdEnvValueStrict {}

      Invoke-MaesterUpWizard `
        -SolutionName automation-account `
        -SubscriptionId '11111111-1111-4111-8111-111111111111'

      Should -Invoke Set-AzdEnvValueStrict -Times 1 -Exactly -ParameterFilter {
        $Name -eq 'SECURITY_GROUP_OBJECT_ID' -and $Value -ceq 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee'
      }
    }
  }

  It 'reprompts after an invalid interactive value and returns the normalized group ID' {
    InModuleScope Maester-UpWizard {
      $responses = [Collections.Generic.Queue[string]]::new()
      $responses.Enqueue('still-not-a-guid')
      $responses.Enqueue('{AAAAAAAA-BBBB-4CCC-8DDD-EEEEEEEEEEEE}')
      Mock Read-Host { $responses.Dequeue() }
      Mock Write-Host {}

      $result = Read-SecurityGroupObjectId -CurrentValue 'invalid-cached-value' -InteractiveWizard $true

      $result | Should -BeExactly 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee'
      Should -Invoke Read-Host -Times 2 -Exactly
      Should -Invoke Write-Host -ParameterFilter {
        [string]$Object -match 'Microsoft Entra ID > Groups > All groups' -and
        [string]$Object -match 'choose No for Include Web App'
      }
    }
  }

  It 'keeps the disabled Web App baseline without validating, persisting, or looking up a group' {
    InModuleScope Maester-UpWizard {
      Mock Test-InteractiveWizard { $false }
      Mock Get-AzdEnvironmentValues {
        @{
          INCLUDE_WEB_APP = 'false'
          INCLUDE_EXCHANGE = 'false'
          INCLUDE_TEAMS = 'false'
          INCLUDE_AZURE = 'false'
          SECURITY_GROUP_OBJECT_ID = 'invalid-but-disabled'
        }
      }
      Mock Set-AzdEnvValueStrict {}
      Mock Invoke-RestMethod { throw 'A disabled Web App must not invoke Graph.' }

      {
        Invoke-MaesterUpWizard `
          -SolutionName automation-account `
          -SubscriptionId '11111111-1111-4111-8111-111111111111'
      } | Should -Not -Throw

      Should -Invoke Set-AzdEnvValueStrict -Times 0 -Exactly -ParameterFilter {
        $Name -eq 'SECURITY_GROUP_OBJECT_ID'
      }
      Should -Invoke Invoke-RestMethod -Times 0 -Exactly
    }
  }
}
