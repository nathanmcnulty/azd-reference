Describe 'Maester nested planning preserves the entrypoint imports' {
  It 'reuses the setup session and leaves approval available in a fresh process' {
    $fixture = {
      param([string]$HooksRoot)
      $ErrorActionPreference = 'Stop'
      $tenantId = '11111111-1111-4111-8111-111111111111'
      $principalId = '22222222-2222-4222-8222-222222222222'
      Import-Module (Join-Path $HooksRoot 'Maester-SetupHelpers.psm1')
      Import-Module (Join-Path $HooksRoot 'Maester-ConsentPlan.psm1')
      $helper = Get-Module Maester-SetupHelpers
      $approval = Get-Module Maester-ConsentPlan
      $inventory = Get-Content (Join-Path $HooksRoot 'Maester-GraphPermissions.json') -Raw | ConvertFrom-Json -AsHashtable
      $roleId = $inventory.applicationRoles['Directory.Read.All'].applicationRoleId

      # Keep both imports and the real request wrapper active. Stub only the
      # session provider and Graph reads. Any write fails the subprocess.
      & $helper {
        param($TenantId, $PrincipalId, $RoleId)
        $script:MaesterGraphSession = @{ TenantId = [guid]$TenantId }
        $script:fixturePrincipalId = $PrincipalId
        $script:fixtureRoleId = $RoleId
        function script:Connect-AzdGraphSession {
          param([guid]$TenantId)
          if ($TenantId -ne $script:MaesterGraphSession.TenantId) { throw 'Unexpected fixture tenant.' }
        }
        function script:Invoke-MgGraphRequest {
          [CmdletBinding()]
          param($Method, $Uri, $OutputType)
          if ($Method -cne 'GET') { throw "Unexpected provider method: $Method" }
          switch -Wildcard ($Uri) {
            "*/servicePrincipals/$script:fixturePrincipalId/appRoleAssignments?*" {
              return [pscustomobject]@{ value = @() }
            }
            "*/servicePrincipals/$script:fixturePrincipalId?*" {
              return [pscustomobject]@{
                id = $script:fixturePrincipalId
                appId = '44444444-4444-4444-8444-444444444444'
                servicePrincipalType = 'ManagedIdentity'
              }
            }
            '*/servicePrincipals?*' {
              return [pscustomobject]@{ value = @([pscustomobject]@{
                id = '33333333-3333-4333-8333-333333333333'
                appId = '00000003-0000-0000-c000-000000000000'
                appRoles = @([pscustomobject]@{
                  id = $script:fixtureRoleId; value = 'Directory.Read.All'
                  isEnabled = $true; allowedMemberTypes = @('Application')
                })
              }) }
            }
            default { throw "Unexpected provider read: $Uri" }
          }
        }
      } $tenantId $principalId $roleId

      $caller = New-Module -Name MaesterNestedConsentCaller -ArgumentList $HooksRoot -ScriptBlock {
        param($Root)
        $script:grantPath = Join-Path $Root 'Grant-MaesterGraphPermissions.ps1'
        function Get-FixtureConsentPlan {
          param($TenantId, $PrincipalId)
          & $script:grantPath -TenantId $TenantId -PrincipalObjectId $PrincipalId -AppRoleValues 'Directory.Read.All'
        }
        Export-ModuleMember -Function Get-FixtureConsentPlan
      }
      Import-Module $caller
      $first = Get-FixtureConsentPlan $tenantId $principalId
      $second = Get-FixtureConsentPlan $tenantId $principalId
      if (@($second.missing).Count -ne 1 -or $second.planHash -cne $first.planHash) {
        throw 'Repeated planning did not produce the expected stable, nonempty delta.'
      }
      Assert-MaesterConsentPlanApproval -Plan $second -ApprovedPlanHash $first.planHash
      Import-Module (Join-Path $HooksRoot 'Maester-InfrastructureOwnership.psm1')
      Assert-MaesterConsentPlanApproval -Plan $second -ApprovedPlanHash $first.planHash
      if (-not [object]::ReferenceEquals($approval, (Get-Module Maester-ConsentPlan))) {
        throw 'Planning replaced the caller approval module.'
      }
      if (-not [object]::ReferenceEquals($helper, (Get-Module Maester-SetupHelpers)) -or
          -not (Test-MaesterGraphSession -TenantId $tenantId)) {
        throw 'Planning discarded the caller helper module or session.'
      }
    }

    $fixturePath = Join-Path $TestDrive 'Test-NestedConsent.ps1'
    $fixture.ToString() | Set-Content -LiteralPath $fixturePath
    $hooksRoot = Join-Path $PSScriptRoot '../components/powershell/maester-azd-hooks'
    $pwshPath = (Get-Process -Id $PID).Path
    $output = & $pwshPath -NoLogo -NoProfile -NonInteractive -File $fixturePath -HooksRoot $hooksRoot 2>&1
    $LASTEXITCODE | Should -Be 0 -Because ($output -join [Environment]::NewLine)
  }
}
