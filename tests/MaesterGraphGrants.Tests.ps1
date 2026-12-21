BeforeDiscovery {
  $repoRoot = Split-Path $PSScriptRoot -Parent
  $grantTargets = @(Get-ChildItem -LiteralPath $repoRoot -Recurse -File -Filter 'Grant-MaesterGraphPermissions.ps1' | ForEach-Object {
    @{ hooksRoot = $_.Directory.FullName; targetName = [IO.Path]::GetRelativePath($repoRoot, $_.FullName) }
  })
}

Describe 'Tenant-bound Maester Graph permission grants: <targetName>' -ForEach $grantTargets {
  BeforeAll {
    Import-Module (Join-Path $hooksRoot 'Maester-SetupHelpers.psm1') -Force
    Import-Module (Join-Path $hooksRoot 'Maester-ConsentPlan.psm1') -Force
    Import-Module (Join-Path $hooksRoot 'Maester-OwnershipJournal.psm1')
    InModuleScope Maester-SetupHelpers {
    function script:Invoke-TestMaesterGraphGrant {
      param($TenantId, $PrincipalObjectId, $AppRoleValues, $PermissionProfile, $IncludeMailSend, $IncludeReportSettingsWrite)
      $plan = & $global:MaesterGrantTestPath @PSBoundParameters
      & $global:MaesterGrantTestPath @PSBoundParameters -Apply -ApprovedPlanHash $plan.planHash
    }
    }
    $global:MaesterGrantTestPath = Join-Path $hooksRoot 'Grant-MaesterGraphPermissions.ps1'
  }

  AfterAll {
    Remove-Module Maester-SetupHelpers, Maester-ConsentPlan -Force -ErrorAction SilentlyContinue
    Remove-Variable MaesterGrantTestPath, MaesterGrantTestState -Scope Global -ErrorAction SilentlyContinue
  }

  BeforeEach {
    $global:MaesterGrantTestState = @{}
    InModuleScope Maester-SetupHelpers {
      $global:MaesterGrantTestState.Tenant = '11111111-1111-4111-8111-111111111111'
      $global:MaesterGrantTestState.Principal = '22222222-2222-4222-8222-222222222222'
      $global:MaesterGrantTestState.Resource = '33333333-3333-4333-8333-333333333333'
      $global:MaesterGrantTestState.Requests = [Collections.Generic.List[object]]::new()
      $global:MaesterGrantTestState.TokenTenants = [Collections.Generic.List[string]]::new()
      $global:MaesterGrantTestState.Assignments = [Collections.Generic.List[object]]::new()
      $global:MaesterGrantTestState.LaterAssignments = @()
      $global:MaesterGrantTestState.NextLink = $null
      $global:MaesterGrantTestState.ListReads = 0
      $global:MaesterGrantTestState.ReadbackVisible = $true
      $global:MaesterGrantTestState.NoReceipt = $false
      $global:MaesterGrantTestState.WrongResponseTuple = $false
      $global:MaesterGrantTestState.PostCount = 0
      $global:MaesterGrantTestState.FailPostNumber = 0
      $global:MaesterGrantTestState.PrincipalType = 'ManagedIdentity'
      $global:MaesterGrantTestState.GraphCount = 1
      $global:MaesterGrantTestState.GraphAppId = '00000003-0000-0000-c000-000000000000'
      $global:MaesterGrantTestState.MalformedPage = $false
      $global:MaesterGrantTestState.PageFailure = $false
      $global:MaesterGrantTestState.EndlessPages = $false
      $global:MaesterGrantTestState.RoleNames = @(
        'Directory.Read.All', 'DirectoryRecommendations.Read.All', 'IdentityRiskEvent.Read.All',
        'Policy.Read.All', 'Policy.Read.ConditionalAccess', 'RoleManagement.Read.All',
        'Reports.Read.All', 'UserAuthenticationMethod.Read.All',
        'DeviceManagementConfiguration.Read.All', 'DeviceManagementServiceConfig.Read.All',
        'DeviceManagementManagedDevices.Read.All', 'DeviceManagementRBAC.Read.All',
        'PrivilegedAccess.Read.AzureAD', 'ReportSettings.Read.All', 'RoleEligibilitySchedule.Read.Directory',
        'SecurityIdentitiesHealth.Read.All', 'SecurityIdentitiesSensors.Read.All',
        'SharePointTenantSettings.Read.All', 'ThreatHunting.Read.All', 'Mail.Send'
      )
      $manifest = Get-Content (Join-Path (Split-Path $global:MaesterGrantTestPath -Parent) 'Maester-GraphPermissions.json') -Raw | ConvertFrom-Json -AsHashtable
      $global:MaesterGrantTestState.RoleIds = @{}
      foreach ($name in $manifest.applicationRoles.Keys) { $global:MaesterGrantTestState.RoleIds[$name] = $manifest.applicationRoles[$name].applicationRoleId }
      $global:MaesterGrantTestState.RoleNames += @($manifest.applicationRoles.Keys | Where-Object { $_ -notin $global:MaesterGrantTestState.RoleNames })
      $global:MaesterGrantTestState.Roles = @($global:MaesterGrantTestState.RoleNames | ForEach-Object {
        [pscustomobject]@{ id = $global:MaesterGrantTestState.RoleIds[$_]; value = $_; isEnabled = $true; allowedMemberTypes = @('Application') }
      })
      # Keep the real helper and REST/token forwarding path loaded while the script imports it.
      Mock Import-Module {} -ParameterFilter { $Name -like '*Maester-SetupHelpers.psm1' -or $Name -like '*Maester-ConsentPlan.psm1' -or $Name -like '*Maester-OwnershipJournal.psm1' }
      Mock Assert-GraphAccess {}
      Mock Test-MaesterGraphSession { $true }
      Mock Get-MaesterGraphSetupClientId { '66666666-6666-4666-8666-666666666666' }
      Mock Start-Sleep {}
      Mock Write-Host {}
      Mock Invoke-GraphRestRequest {
        param($Method, $Uri, $TenantId, $Body)
        $global:MaesterGrantTestState.Requests.Add([pscustomobject]@{ Method = $Method; Uri = $Uri; Body = $Body; Authorization = $TenantId })
        if ($TenantId -ne $global:MaesterGrantTestState.Tenant) { throw 'Request used the ambient tenant.' }
        $global:MaesterGrantTestState.TokenTenants.Add([string]$TenantId)
        if ($Uri -match '/servicePrincipals/[0-9a-f-]+\?') { return [pscustomobject]@{ id = $global:MaesterGrantTestState.Principal; appId = '44444444-4444-4444-8444-444444444444'; servicePrincipalType = $global:MaesterGrantTestState.PrincipalType } }
        if ($Uri -like '*/organization?*') { return [pscustomobject]@{ value = @([pscustomobject]@{ id = $global:MaesterGrantTestState.Tenant }) } }
        if (([string]$Uri).StartsWith('https://graph.microsoft.com/v1.0/servicePrincipals?')) {
          return [pscustomobject]@{ value = @(for ($i = 0; $i -lt $global:MaesterGrantTestState.GraphCount; $i++) {
            [pscustomobject]@{ id = $global:MaesterGrantTestState.Resource; appId = $global:MaesterGrantTestState.GraphAppId; appRoles = $global:MaesterGrantTestState.Roles }
          }) }
        }
        if ($Method -eq 'POST') {
          $global:MaesterGrantTestState.PostCount++
          if ($global:MaesterGrantTestState.FailPostNumber -eq $global:MaesterGrantTestState.PostCount) { throw 'Synthetic grant transport failure.' }
          $assignment = $Body | ConvertFrom-Json
          if (-not $global:MaesterGrantTestState.NoReceipt) { $assignment | Add-Member -NotePropertyName id -NotePropertyValue "assignment-$($global:MaesterGrantTestState.PostCount)" }
          if ($global:MaesterGrantTestState.WrongResponseTuple) { $assignment.principalId = '77777777-7777-4777-8777-777777777777' }
          if ($global:MaesterGrantTestState.ReadbackVisible) { $global:MaesterGrantTestState.Assignments.Add($assignment) }
          return $assignment
        }
        $global:MaesterGrantTestState.ListReads++
        if ($global:MaesterGrantTestState.MalformedPage) { return [pscustomobject]@{ unexpected = @() } }
        if ($Uri -like '*skiptoken*') {
          if ($global:MaesterGrantTestState.PageFailure) { throw 'Synthetic page two failure.' }
          if ($global:MaesterGrantTestState.EndlessPages) {
            return [pscustomobject]@{ value = @(); '@odata.nextLink' = "https://graph.microsoft.com/v1.0/servicePrincipals/$($global:MaesterGrantTestState.Principal)/appRoleAssignments?`$skiptoken=$($global:MaesterGrantTestState.ListReads)" }
          }
          return [pscustomobject]@{ value = $global:MaesterGrantTestState.LaterAssignments; '@odata.nextLink' = $global:MaesterGrantTestState.NextLink }
        }
        $page = [pscustomobject]@{ value = @($global:MaesterGrantTestState.Assignments.ToArray()) }
        if ($global:MaesterGrantTestState.NextLink) { $page | Add-Member -NotePropertyName '@odata.nextLink' -NotePropertyValue $global:MaesterGrantTestState.NextLink }
        return $page
      }
    }
  }

  It 'plans and applies only the exact locked Maester 2.2 role IDs for <Case>' -ForEach @(
    @{ Case = 'implicit Extended'; Profile = $null; Expected = 'Extended'; Count = 19 }
    @{ Case = 'explicit blank'; Profile = ''; Expected = 'Extended'; Count = 19 }
    @{ Case = 'explicit Extended'; Profile = 'Extended'; Expected = 'Extended'; Count = 19 }
    @{ Case = 'explicit Minimal'; Profile = 'Minimal'; Expected = 'Minimal'; Count = 8 }
  ) {
    InModuleScope Maester-SetupHelpers -Parameters @{ Profile = $Profile; Expected = $Expected; Count = $Count } {
      $state = $global:MaesterGrantTestState
      $params = @{ TenantId = $state.Tenant; PrincipalObjectId = $state.Principal; MaesterVersion = '2.2.0' }
      if ($null -ne $Profile) { $params.PermissionProfile = $Profile }
      $existing = [pscustomobject]@{ id = 'existing-mail'; principalId = $state.Principal; resourceId = $state.Resource; appRoleId = $state.RoleIds['Mail.Send'] }
      $state.Assignments.Add($existing)
      $expectedIds = @($state.RoleNames[0..($Count-1)] | ForEach-Object { $state.RoleIds[$_] })

      $plan = & $global:MaesterGrantTestPath @params
      $plan.details.maesterVersion | Should -BeExactly '2.2.0'
      $plan.details.profile | Should -BeExactly $Expected
      $plan.details.includeMailSend | Should -BeFalse
      $plan.details.includeReportSettingsWrite | Should -BeFalse
      @($plan.details.preservedExistingOptionalCapabilities) | Should -Contain 'Mail.Send'
      @($plan.desired | ForEach-Object { $_.Split('/')[1] } | Sort-Object) | Should -Be @($expectedIds | Sort-Object)
      $state.PostCount | Should -Be 0

      & $global:MaesterGrantTestPath @params -Apply -ApprovedPlanHash $plan.planHash
      $state.PostCount | Should -Be $Count
      @($state.Requests | Where-Object Method -EQ 'POST' | ForEach-Object { ($_.Body | ConvertFrom-Json).appRoleId } | Sort-Object) |
        Should -Be @($expectedIds | Sort-Object)
      $state.Assignments | Should -Contain $existing
      @($state.Requests | Where-Object Method -EQ 'DELETE').Count | Should -Be 0
    }
  }

  It 'rejects unauthorized Maester 2.2 request <Case> before any Graph calls' -ForEach @(
    @{ Case = 'Full'; Overrides = @{ PermissionProfile = 'Full' }; Failure = '*requires permission profile Minimal or Extended*' }
    @{ Case = 'unknown profile'; Overrides = @{ PermissionProfile = 'Unknown' }; Failure = '*requires permission profile Minimal or Extended*' }
    @{ Case = 'unknown runtime'; Overrides = @{ MaesterVersion = '2.4.0' }; Failure = '*MaesterVersion*' }
    @{ Case = '2.3-only role'; Overrides = @{ AppRoleValues = @('EntitlementManagement.Read.All') }; Failure = '*outside the selected Maester 2.2.0*' }
    @{ Case = 'Extended role in Minimal'; Overrides = @{ PermissionProfile = 'Minimal'; AppRoleValues = @('PrivilegedAccess.Read.AzureAD') }; Failure = '*outside the selected Maester 2.2.0*' }
    @{ Case = 'disabled optional role'; Overrides = @{ AppRoleValues = @('Mail.Send') }; Failure = '*outside the selected Maester 2.2.0*' }
  ) {
    InModuleScope Maester-SetupHelpers -Parameters @{ Overrides = $Overrides; Failure = $Failure } {
      $state = $global:MaesterGrantTestState
      $params = @{ TenantId = $state.Tenant; PrincipalObjectId = $state.Principal; MaesterVersion = '2.2.0' }
      foreach ($key in $Overrides.Keys) { $params[$key] = $Overrides[$key] }
      { & $global:MaesterGrantTestPath @params -Apply -ApprovedPlanHash ('a' * 64) } | Should -Throw $Failure
      $state.Requests.Count | Should -Be 0
    }
  }

  It 'rejects Maester 2.2 apply when <Case> invalidates the approval' -ForEach @(
    @{ Case = 'runtime omitted'; Change = 'Runtime' }
    @{ Case = 'profile changed'; Change = 'Profile' }
    @{ Case = 'role changed'; Change = 'Role' }
    @{ Case = 'capability enabled'; Change = 'Capability' }
    @{ Case = 'approval missing'; Change = 'Approval' }
  ) {
    InModuleScope Maester-SetupHelpers -Parameters @{ Change = $Change } {
      $state = $global:MaesterGrantTestState
      $params = @{ TenantId = $state.Tenant; PrincipalObjectId = $state.Principal; MaesterVersion = '2.2.0'; PermissionProfile = 'Minimal'; AppRoleValues = @('Directory.Read.All') }
      $plan = & $global:MaesterGrantTestPath @params
      $approval = @{ ApprovedPlanHash = $plan.planHash }
      switch ($Change) {
        'Runtime' { $params.Remove('MaesterVersion') }
        'Profile' { $params.PermissionProfile = 'Extended' }
        'Role' { $params.AppRoleValues = @('Reports.Read.All') }
        'Capability' { $params.IncludeMailSend = $true }
        'Approval' { $approval.Clear() }
      }
      { & $global:MaesterGrantTestPath @params -Apply @approval } | Should -Throw '*approv*'
      $state.PostCount | Should -Be 0
    }
  }

  It 'keeps 2.2 optional capabilities separate and rejects changed role IDs before applying' {
    InModuleScope Maester-SetupHelpers {
      $state = $global:MaesterGrantTestState
      $params = @{ TenantId = $state.Tenant; PrincipalObjectId = $state.Principal; MaesterVersion = '2.2.0'; PermissionProfile = 'Minimal'; IncludeMailSend = $true }
      $plan = & $global:MaesterGrantTestPath @params
      $plan.desired.Count | Should -Be 9
      $plan.desired | Should -Contain "$($state.Resource)/$($state.RoleIds['Mail.Send'])/Mail.Send"
      $plan.details.includeReportSettingsWrite | Should -BeFalse
      ($state.Roles | Where-Object value -CEQ 'Mail.Send').id = '77777777-7777-4777-8777-777777777777'
      { & $global:MaesterGrantTestPath @params -Apply -ApprovedPlanHash $plan.planHash } |
        Should -Throw '*does not match the reviewed manifest identifier*'
      $state.PostCount | Should -Be 0
    }
  }

  It 'keeps the default and explicit Maester 2.3 Full plans identical' {
    InModuleScope Maester-SetupHelpers {
      $state = $global:MaesterGrantTestState
      $params = @{ TenantId = $state.Tenant; PrincipalObjectId = $state.Principal }
      $default = & $global:MaesterGrantTestPath @params
      $explicit = & $global:MaesterGrantTestPath @params -MaesterVersion '2.3.0'
      $default.details.maesterVersion | Should -BeExactly '2.3.0'
      $default.details.profile | Should -BeExactly 'Full'
      $default.desired.Count | Should -Be 27
      $default.planHash | Should -BeExactly $explicit.planHash
      $state.PostCount | Should -Be 0
    }
  }

  It 'retains the stock 2.3 profile allowlist even with an explicit role list' {
    InModuleScope Maester-SetupHelpers {
      $state = $global:MaesterGrantTestState
      { & $global:MaesterGrantTestPath -TenantId $state.Tenant -PrincipalObjectId $state.Principal `
        -MaesterVersion '2.3.0' -PermissionProfile 'Unknown' -AppRoleValues 'Directory.Read.All' } |
        Should -Throw '*Choose Minimal, Full, or Extended*'
      $state.Requests.Count | Should -Be 0
    }
  }

  It 'preserves the original positional profile argument and managed-identity default' {
    InModuleScope Maester-SetupHelpers {
      $plan = & $global:MaesterGrantTestPath $global:MaesterGrantTestState.Tenant $global:MaesterGrantTestState.Principal 'Minimal'
      $plan.details.profile | Should -BeExactly 'Minimal'
      $plan.details.targetProvenance.targetType | Should -BeExactly 'ManagedIdentity'
      $plan.desired.Count | Should -Be 8
      @($global:MaesterGrantTestState.Requests | Where-Object Method -eq 'POST').Count | Should -Be 0
    }
  }

  It 'preserves original positional role and optional capability arguments' {
    InModuleScope Maester-SetupHelpers {
      $roles = @('Directory.Read.All', 'Mail.Send', 'ReportSettings.ReadWrite.All')
      $plan = & $global:MaesterGrantTestPath $global:MaesterGrantTestState.Tenant $global:MaesterGrantTestState.Principal 'Minimal' $roles $true $true
      $plan.details.profile | Should -BeExactly 'Minimal'
      $plan.details.includeMailSend | Should -BeTrue
      $plan.details.includeReportSettingsWrite | Should -BeTrue
      $plan.desired.Count | Should -Be 3
      $plan.details.targetProvenance.targetType | Should -BeExactly 'ManagedIdentity'
      @($global:MaesterGrantTestState.Requests | Where-Object Method -eq 'POST').Count | Should -Be 0
    }
  }

  It 'binds principal lookup, plan inventory, apply and readback to the selected tenant' {
    InModuleScope Maester-SetupHelpers {
      Invoke-TestMaesterGraphGrant -TenantId $global:MaesterGrantTestState.Tenant -PrincipalObjectId $global:MaesterGrantTestState.Principal -AppRoleValues 'Directory.Read.All'
      @($global:MaesterGrantTestState.TokenTenants | Where-Object { $_ -ne $global:MaesterGrantTestState.Tenant }).Count | Should -Be 0
      $global:MaesterGrantTestState.TokenTenants.Count | Should -Be 8
      @($global:MaesterGrantTestState.Requests | Where-Object Method -eq 'POST').Count | Should -Be 1
      $global:MaesterGrantTestState.ListReads | Should -Be 3
      $body = ($global:MaesterGrantTestState.Requests | Where-Object Method -eq 'POST').Body | ConvertFrom-Json
      $body.principalId | Should -Be $global:MaesterGrantTestState.Principal
      $body.resourceId | Should -Be $global:MaesterGrantTestState.Resource
      $body.appRoleId | Should -Be $global:MaesterGrantTestState.RoleIds['Directory.Read.All']
    }
  }

  It 'finds an exact grant on a later page without posting a duplicate' {
    InModuleScope Maester-SetupHelpers {
      $global:MaesterGrantTestState.NextLink = "https://graph.microsoft.com/v1.0/servicePrincipals/$($global:MaesterGrantTestState.Principal)/appRoleAssignments?`$skiptoken=page2"
      $global:MaesterGrantTestState.LaterAssignments = @([pscustomobject]@{ principalId = $global:MaesterGrantTestState.Principal; resourceId = $global:MaesterGrantTestState.Resource; appRoleId = $global:MaesterGrantTestState.RoleIds['Directory.Read.All'] })
      Mock Invoke-GraphRestRequest {
        param($Method, $Uri, $TenantId)
        $global:MaesterGrantTestState.Requests.Add([pscustomobject]@{ Method = $Method; Uri = $Uri; Authorization = $TenantId })
        if ($TenantId -ne $global:MaesterGrantTestState.Tenant) { throw 'Request used the ambient tenant.' }
        $global:MaesterGrantTestState.TokenTenants.Add([string]$TenantId)
        if ($Uri -match '/servicePrincipals/[0-9a-f-]+\?') { return [pscustomobject]@{ id = $global:MaesterGrantTestState.Principal; appId = '44444444-4444-4444-8444-444444444444'; servicePrincipalType = $global:MaesterGrantTestState.PrincipalType } }
        if ($Uri -like '*/organization?*') { return [pscustomobject]@{ value = @() } }
        if (([string]$Uri).StartsWith('https://graph.microsoft.com/v1.0/servicePrincipals?')) { return [pscustomobject]@{ value = @([pscustomobject]@{ id = $global:MaesterGrantTestState.Resource; appId = $global:MaesterGrantTestState.GraphAppId; appRoles = $global:MaesterGrantTestState.Roles }) } }
        if ($Uri -like '*skiptoken*') { return [pscustomobject]@{ value = $global:MaesterGrantTestState.LaterAssignments } }
        return [pscustomobject]@{ value = @(); '@odata.nextLink' = $global:MaesterGrantTestState.NextLink }
      }
      Invoke-TestMaesterGraphGrant -TenantId $global:MaesterGrantTestState.Tenant -PrincipalObjectId $global:MaesterGrantTestState.Principal -AppRoleValues 'Directory.Read.All'
      @($global:MaesterGrantTestState.Requests | Where-Object Method -eq 'POST').Count | Should -Be 0
      $global:MaesterGrantTestState.TokenTenants.Count | Should -Be 8
      @($global:MaesterGrantTestState.TokenTenants | Where-Object { $_ -ne $global:MaesterGrantTestState.Tenant }).Count | Should -Be 0
    }
  }

  It 'rejects unsafe continuation <link> before any POST' -TestCases @(
    @{ link = 'https://other.example/v1.0/servicePrincipals/22222222-2222-4222-8222-222222222222/appRoleAssignments' }
    @{ link = 'http://graph.microsoft.com/v1.0/servicePrincipals/22222222-2222-4222-8222-222222222222/appRoleAssignments' }
    @{ link = 'https://graph.microsoft.com:444/v1.0/servicePrincipals/22222222-2222-4222-8222-222222222222/appRoleAssignments' }
    @{ link = 'https://user@graph.microsoft.com/v1.0/servicePrincipals/22222222-2222-4222-8222-222222222222/appRoleAssignments' }
    @{ link = 'https://graph.microsoft.com/v1.0/servicePrincipals/other/appRoleAssignments' }
    @{ link = '/v1.0/servicePrincipals/22222222-2222-4222-8222-222222222222/appRoleAssignments' }
  ) {
    param($link)
    InModuleScope Maester-SetupHelpers -Parameters @{ link = $link } {
      $global:MaesterGrantTestState.NextLink = $link
      { Invoke-TestMaesterGraphGrant -TenantId $global:MaesterGrantTestState.Tenant -PrincipalObjectId $global:MaesterGrantTestState.Principal -AppRoleValues 'Directory.Read.All' } | Should -Throw '*expected secure collection*'
      @($global:MaesterGrantTestState.Requests | Where-Object Method -eq 'POST').Count | Should -Be 0
      $global:MaesterGrantTestState.Requests.Count | Should -Be 3
    }
  }

  It 'fails closed for repeated pages, page limits, incomplete responses and page failures' -TestCases @(
    @{ mode = 'loop'; expected = '*repeated a page*' }
    @{ mode = 'limit'; expected = '*exceeded its limit*' }
    @{ mode = 'malformed'; expected = '*missing its value collection*' }
    @{ mode = 'failure'; expected = '*Synthetic page two failure*' }
  ) {
    param($mode, $expected)
    InModuleScope Maester-SetupHelpers -Parameters @{ mode = $mode; expected = $expected } {
      $global:MaesterGrantTestState.NextLink = "https://graph.microsoft.com/v1.0/servicePrincipals/$($global:MaesterGrantTestState.Principal)/appRoleAssignments?`$skiptoken=page2"
      $global:MaesterGrantTestState.EndlessPages = $mode -eq 'limit'
      $global:MaesterGrantTestState.MalformedPage = $mode -eq 'malformed'
      $global:MaesterGrantTestState.PageFailure = $mode -eq 'failure'
      { Invoke-TestMaesterGraphGrant -TenantId $global:MaesterGrantTestState.Tenant -PrincipalObjectId $global:MaesterGrantTestState.Principal -AppRoleValues 'Directory.Read.All' } | Should -Throw $expected
      @($global:MaesterGrantTestState.Requests | Where-Object Method -eq 'POST').Count | Should -Be 0
      $global:MaesterGrantTestState.ListReads | Should -BeLessOrEqual 100
    }
  }

  It 'preserves <profile> permissions with IncludeMailSend=<mail>' -TestCases @(
    @{ profile = 'Minimal'; mail = $false; count = 8 }
    @{ profile = 'Minimal'; mail = $true; count = 9 }
    @{ profile = 'Extended'; mail = $false; count = 19 }
    @{ profile = 'Extended'; mail = $true; count = 20 }
  ) {
    param($profile, $mail, $count)
    InModuleScope Maester-SetupHelpers -Parameters @{ profile = $profile; mail = $mail; count = $count } {
      Invoke-TestMaesterGraphGrant -TenantId $global:MaesterGrantTestState.Tenant -PrincipalObjectId $global:MaesterGrantTestState.Principal -PermissionProfile $profile -IncludeMailSend $mail
      $actual = @($global:MaesterGrantTestState.Assignments | ForEach-Object appRoleId | Sort-Object)
      $expected = @($global:MaesterGrantTestState.RoleNames[0..$(if ($profile -eq 'Minimal') { 7 } else { 18 })])
      if ($mail) { $expected += 'Mail.Send' }
      $actual.Count | Should -Be $count
      ($actual -join ',') | Should -Be (($expected | ForEach-Object { $global:MaesterGrantTestState.RoleIds[$_] } | Sort-Object) -join ',')
    }
  }

  It 'preserves explicit role selection and deduplicates requested values' {
    InModuleScope Maester-SetupHelpers {
      Invoke-TestMaesterGraphGrant -TenantId $global:MaesterGrantTestState.Tenant -PrincipalObjectId $global:MaesterGrantTestState.Principal -PermissionProfile Extended -AppRoleValues 'Reports.Read.All','Reports.Read.All' -IncludeMailSend $true
      $global:MaesterGrantTestState.Assignments.Count | Should -Be 1
      $global:MaesterGrantTestState.Assignments[0].appRoleId | Should -Be $global:MaesterGrantTestState.RoleIds['Reports.Read.All']
    }
  }

  It 'validates all requested roles before posting and rejects disabled roles' -TestCases @(
    @{ disabled = $false }
    @{ disabled = $true }
  ) {
    param($disabled)
    InModuleScope Maester-SetupHelpers -Parameters @{ disabled = $disabled } {
      if ($disabled) { $global:MaesterGrantTestState.Roles[0].isEnabled = $false }
      $roles = if ($disabled) { @('Directory.Read.All') } else { @('Directory.Read.All', 'Unknown.Role') }
      { Invoke-TestMaesterGraphGrant -TenantId $global:MaesterGrantTestState.Tenant -PrincipalObjectId $global:MaesterGrantTestState.Principal -AppRoleValues $roles } | Should -Throw '*role*'
      @($global:MaesterGrantTestState.Requests | Where-Object Method -eq 'POST').Count | Should -Be 0
    }
  }

  It 'does not mistake another principal or resource for the requested grant' {
    InModuleScope Maester-SetupHelpers {
      $global:MaesterGrantTestState.Assignments.Add([pscustomobject]@{ principalId = 'other'; resourceId = $global:MaesterGrantTestState.Resource; appRoleId = $global:MaesterGrantTestState.RoleIds['Directory.Read.All'] })
      $global:MaesterGrantTestState.Assignments.Add([pscustomobject]@{ principalId = $global:MaesterGrantTestState.Principal; resourceId = 'other'; appRoleId = $global:MaesterGrantTestState.RoleIds['Directory.Read.All'] })
      Invoke-TestMaesterGraphGrant -TenantId $global:MaesterGrantTestState.Tenant -PrincipalObjectId $global:MaesterGrantTestState.Principal -AppRoleValues 'Directory.Read.All'
      @($global:MaesterGrantTestState.Requests | Where-Object Method -eq 'POST').Count | Should -Be 1
    }
  }

  It 'fails rather than announcing success when exact readback never appears' {
    InModuleScope Maester-SetupHelpers {
      $global:MaesterGrantTestState.ReadbackVisible = $false
      { Invoke-TestMaesterGraphGrant -TenantId $global:MaesterGrantTestState.Tenant -PrincipalObjectId $global:MaesterGrantTestState.Principal -AppRoleValues 'Directory.Read.All' } | Should -Throw '*could not be verified*'
      $global:MaesterGrantTestState.ListReads | Should -Be 5
      @($global:MaesterGrantTestState.Requests | Where-Object Method -eq 'POST').Count | Should -Be 1
      Should -Invoke Start-Sleep -Times 2 -Exactly
      Should -Invoke Write-Host -Times 0 -ParameterFilter { $Object -eq 'Graph app role assignment completed and verified.' }
    }
  }

  It 'requires a unique Graph service principal before granting' -TestCases @(@{ count = 0 }, @{ count = 2 }) {
    param($count)
    InModuleScope Maester-SetupHelpers -Parameters @{ count = $count } {
      $global:MaesterGrantTestState.GraphCount = $count
      { Invoke-TestMaesterGraphGrant -TenantId $global:MaesterGrantTestState.Tenant -PrincipalObjectId $global:MaesterGrantTestState.Principal -AppRoleValues 'Directory.Read.All' } | Should -Throw '*Exactly one Microsoft Graph*'
      @($global:MaesterGrantTestState.Requests | Where-Object Method -eq 'POST').Count | Should -Be 0
    }
  }
  It 'rejects a different resource service principal even when the filtered result has one row' {
    InModuleScope Maester-SetupHelpers {
      $global:MaesterGrantTestState.GraphAppId = 'different-application'
      { Invoke-TestMaesterGraphGrant -TenantId $global:MaesterGrantTestState.Tenant -PrincipalObjectId $global:MaesterGrantTestState.Principal -AppRoleValues 'Directory.Read.All' } | Should -Throw '*not Microsoft Graph*'
      @($global:MaesterGrantTestState.Requests | Where-Object Method -eq 'POST').Count | Should -Be 0
    }
  }

  It 'preserves partial existing grants and reruns without adding duplicates' {
    InModuleScope Maester-SetupHelpers {
      $global:MaesterGrantTestState.Assignments.Add([pscustomobject]@{ principalId = $global:MaesterGrantTestState.Principal; resourceId = $global:MaesterGrantTestState.Resource; appRoleId = $global:MaesterGrantTestState.RoleIds['Directory.Read.All'] })
      Invoke-TestMaesterGraphGrant -TenantId $global:MaesterGrantTestState.Tenant -PrincipalObjectId $global:MaesterGrantTestState.Principal -AppRoleValues 'Directory.Read.All','Reports.Read.All'
      Invoke-TestMaesterGraphGrant -TenantId $global:MaesterGrantTestState.Tenant -PrincipalObjectId $global:MaesterGrantTestState.Principal -AppRoleValues 'Directory.Read.All','Reports.Read.All'
      @($global:MaesterGrantTestState.Requests | Where-Object Method -eq 'POST').Count | Should -Be 1
      $global:MaesterGrantTestState.Assignments.Count | Should -Be 2
    }
  }

  It 'returns a complete versioned Full plan by default without writes or mail' {
    InModuleScope Maester-SetupHelpers {
      $plan = & $global:MaesterGrantTestPath -TenantId $global:MaesterGrantTestState.Tenant -PrincipalObjectId $global:MaesterGrantTestState.Principal
      $plan.schemaVersion | Should -Be '1.0'
      $plan.details.maesterVersion | Should -Be '2.3.0'
      $plan.details.consequences['Sites.Read.All'] | Should -Match 'documents and list items across all site collections'
      $plan.desired.Count | Should -Be 27
      $plan.missing.Count | Should -Be 27
      $plan.desired -join ',' | Should -Not -Match 'Mail.Send|ReportSettings.ReadWrite.All|AppRoleAssignment.ReadWrite.All'
      $plan.planHash | Should -Match '^[a-f0-9]{64}$'
      @($global:MaesterGrantTestState.Requests | Where-Object Method -eq 'POST').Count | Should -Be 0
    }
  }

  It 'requires explicit current-plan approval before the first mutation' -ForEach @(@{ approved = '' }, @{ approved = ('a' * 64) }) {
    InModuleScope Maester-SetupHelpers -Parameters @{ approved = $approved } {
      { & $global:MaesterGrantTestPath -TenantId $global:MaesterGrantTestState.Tenant -PrincipalObjectId $global:MaesterGrantTestState.Principal -Apply -ApprovedPlanHash $approved } | Should -Throw '*requires approval*'
      @($global:MaesterGrantTestState.Requests | Where-Object Method -eq 'POST').Count | Should -Be 0
    }
  }

  It 'rejects stale approval after the desired capability or observed delta changes' {
    InModuleScope Maester-SetupHelpers {
      $grantParams = @{ TenantId = $global:MaesterGrantTestState.Tenant; PrincipalObjectId = $global:MaesterGrantTestState.Principal; PermissionProfile = 'Minimal' }
      $plan = & $global:MaesterGrantTestPath @grantParams
      { & $global:MaesterGrantTestPath @grantParams -IncludeMailSend $true -Apply -ApprovedPlanHash $plan.planHash } | Should -Throw '*requires approval*'
      $global:MaesterGrantTestState.Assignments.Add([pscustomobject]@{ principalId = $grantParams.PrincipalObjectId; resourceId = $global:MaesterGrantTestState.Resource; appRoleId = $global:MaesterGrantTestState.RoleIds['Directory.Read.All'] })
      { & $global:MaesterGrantTestPath @grantParams -Apply -ApprovedPlanHash $plan.planHash } | Should -Throw '*requires approval*'
      @($global:MaesterGrantTestState.Requests | Where-Object Method -eq 'POST').Count | Should -Be 0
    }
  }

  It 'keeps both optional write capabilities separately selected in the plan' {
    InModuleScope Maester-SetupHelpers {
      $grantParams = @{ TenantId = $global:MaesterGrantTestState.Tenant; PrincipalObjectId = $global:MaesterGrantTestState.Principal; PermissionProfile = 'Minimal' }
      $mail = & $global:MaesterGrantTestPath @grantParams -IncludeMailSend $true
      $mail.desired -join ',' | Should -Match 'Mail.Send'
      $mail.desired -join ',' | Should -Not -Match 'ReportSettings.ReadWrite.All'
      $settings = & $global:MaesterGrantTestPath @grantParams -IncludeReportSettingsWrite $true
      $settings.desired -join ',' | Should -Match 'ReportSettings.ReadWrite.All'
      $settings.details.consequences['ReportSettings.ReadWrite.All'] | Should -Match 'Restoration can fail'
      $mail.details.consequences['Mail.Send'] | Should -Match 'Sends mail as a user'
      $settings.desired -join ',' | Should -Not -Match 'Mail.Send'
      { & $global:MaesterGrantTestPath @grantParams -AppRoleValues 'Mail.Send' } | Should -Throw '*separate IncludeMailSend*'
      { & $global:MaesterGrantTestPath @grantParams -AppRoleValues 'ReportSettings.ReadWrite.All' } | Should -Throw '*separate IncludeReportSettingsWrite*'
    }
  }

  It 'rejects non-managed runtime identities and permission-managing roles before writes' {
    InModuleScope Maester-SetupHelpers {
      $grantParams = @{ TenantId = $global:MaesterGrantTestState.Tenant; PrincipalObjectId = $global:MaesterGrantTestState.Principal }
      $global:MaesterGrantTestState.PrincipalType = 'Application'
      { & $global:MaesterGrantTestPath @grantParams } | Should -Throw '*managed identity*'
      { & $global:MaesterGrantTestPath @grantParams -AppRoleValues 'AppRoleAssignment.ReadWrite.All' } | Should -Throw '*write-capable or permission-managing*'
      { & $global:MaesterGrantTestPath @grantParams -AppRoleValues 'DelegatedPermissionGrant.ReadWrite.All' } | Should -Throw '*write-capable or permission-managing*'
      @($global:MaesterGrantTestState.Requests | Where-Object Method -eq 'POST').Count | Should -Be 0
    }
  }

  It 'rejects an application-role ID that differs from the reviewed manifest' {
    InModuleScope Maester-SetupHelpers {
      $global:MaesterGrantTestState.Roles[0].id = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
      { & $global:MaesterGrantTestPath -TenantId $global:MaesterGrantTestState.Tenant -PrincipalObjectId $global:MaesterGrantTestState.Principal -PermissionProfile Minimal } | Should -Throw '*reviewed manifest identifier*'
      @($global:MaesterGrantTestState.Requests | Where-Object Method -eq 'POST').Count | Should -Be 0
    }
  }

  It 'discloses preserved optional permissions even when their desired capabilities are disabled' {
    InModuleScope Maester-SetupHelpers {
      foreach ($name in @('Mail.Send', 'ReportSettings.ReadWrite.All', 'Sites.Read.All')) {
        $global:MaesterGrantTestState.Assignments.Add([pscustomobject]@{ principalId = $global:MaesterGrantTestState.Principal; resourceId = $global:MaesterGrantTestState.Resource; appRoleId = $global:MaesterGrantTestState.RoleIds[$name] })
      }
      $plan = & $global:MaesterGrantTestPath -TenantId $global:MaesterGrantTestState.Tenant -PrincipalObjectId $global:MaesterGrantTestState.Principal -PermissionProfile Minimal
      @($plan.details.preservedExistingOptionalCapabilities) | Should -Be @('Mail.Send', 'ReportSettings.ReadWrite.All', 'Sites.Read.All')
      $plan.details.preservedExistingGraphRoles.Count | Should -Be 3
      $plan.details.consequences['ReportSettings.ReadWrite.All'] | Should -Match 'Restoration can fail'
      $plan.details.consequences['Sites.Read.All'] | Should -Match 'documents and list items'
      $plan.details.consequences['Mail.Send'] | Should -Match 'Sends mail as a user'
      $plan.details.existingAccessNotice | Should -Match 'does not configure or trigger report delivery'
      $plan.desired -join ',' | Should -Not -Match 'Mail.Send|ReportSettings.ReadWrite.All|Sites.Read.All'
      @($global:MaesterGrantTestState.Requests | Where-Object Method -eq 'POST').Count | Should -Be 0
    }
  }

  Context 'durable azd grant ownership' {
    BeforeEach {
      $journalRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString())
      $null = New-Item -ItemType Directory -Path $journalRoot
      $binding = @{
        environmentName = 'test'; solutionName = 'container-app-job'
        tenantId = '11111111-1111-4111-8111-111111111111'
        subscriptionId = '55555555-5555-4555-8555-555555555555'
        setupClientId = '66666666-6666-4666-8666-666666666666'
        resourceGroupId = '/subscriptions/55555555-5555-4555-8555-555555555555/resourceGroups/rg-test'
        runtimePrincipalId = '22222222-2222-4222-8222-222222222222'
      }
      $global:MaesterGrantJournalSession = Open-MaesterOwnershipJournal -ProjectRoot $journalRoot -Binding $binding
    }
    AfterEach {
      $global:MaesterGrantJournalSession.Dispose()
      Remove-Variable MaesterGrantJournalSession -Scope Global
    }

    It 'blocks journaled grants with <BindingCase> runtime principal binding before writes' -ForEach @(
      @{BindingCase='missing'}, @{BindingCase='different'}
    ) {
      $global:MaesterGrantJournalSession.Dispose()
      $root = Join-Path $TestDrive ([guid]::NewGuid().ToString())
      $null = New-Item -ItemType Directory -Path $root
      if ($BindingCase -eq 'missing') { $binding.Remove('runtimePrincipalId') }
      else { $binding.runtimePrincipalId = '99999999-9999-4999-8999-999999999999' }
      $global:MaesterGrantJournalSession = Open-MaesterOwnershipJournal -ProjectRoot $root -Binding $binding
      InModuleScope Maester-SetupHelpers {
        $params = @{TenantId=$global:MaesterGrantTestState.Tenant;PrincipalObjectId=$global:MaesterGrantTestState.Principal;AppRoleValues=@('Directory.Read.All');OwnershipSession=$global:MaesterGrantJournalSession}
        $plan = & $global:MaesterGrantTestPath @params
        { & $global:MaesterGrantTestPath @params -Apply -ApprovedPlanHash $plan.planHash } | Should -Throw '*exact deployment binding*'
        @($global:MaesterGrantTestState.Requests | Where-Object Method -eq 'POST').Count | Should -Be 0
        (Get-MaesterOwnershipJournal -Session $global:MaesterGrantJournalSession).records.Count | Should -Be 0
      }
    }

    It 'persists exact assignment identity immediately and keeps it after a no-op rerun' {
      InModuleScope Maester-SetupHelpers {
        $params = @{ TenantId = $global:MaesterGrantTestState.Tenant; PrincipalObjectId = $global:MaesterGrantTestState.Principal; AppRoleValues = @('Directory.Read.All'); OwnershipSession = $global:MaesterGrantJournalSession }
        $plan = & $global:MaesterGrantTestPath @params
        $null = & $global:MaesterGrantTestPath @params -Apply -ApprovedPlanHash $plan.planHash
        $first = Get-MaesterOwnershipJournal -Session $global:MaesterGrantJournalSession
        $first.records.Count | Should -Be 1
        $first.records[0].state | Should -BeExactly 'applied'
        $first.records[0].exactIds.assignmentId | Should -BeExactly 'assignment-1'
        $first.records[0].expected.principalId | Should -BeExactly $global:MaesterGrantTestState.Principal
        $plan = & $global:MaesterGrantTestPath @params
        $null = & $global:MaesterGrantTestPath @params -Apply -ApprovedPlanHash $plan.planHash
        $later = Get-MaesterOwnershipJournal -Session $global:MaesterGrantJournalSession
        $later.records.Count | Should -Be 1
        $later.records[0].operationId | Should -BeExactly $first.records[0].operationId
        $global:MaesterGrantTestState.PostCount | Should -Be 1
      }
    }

    It 'retains acknowledged writes and the next pending operation after partial failure' {
      InModuleScope Maester-SetupHelpers {
        $global:MaesterGrantTestState.FailPostNumber = 2
        $params = @{ TenantId = $global:MaesterGrantTestState.Tenant; PrincipalObjectId = $global:MaesterGrantTestState.Principal; AppRoleValues = @('Directory.Read.All', 'Reports.Read.All'); OwnershipSession = $global:MaesterGrantJournalSession }
        $plan = & $global:MaesterGrantTestPath @params
        { & $global:MaesterGrantTestPath @params -Apply -ApprovedPlanHash $plan.planHash } | Should -Throw '*Synthetic grant transport failure*'
        $journal = Get-MaesterOwnershipJournal -Session $global:MaesterGrantJournalSession
        $journal.records.Count | Should -Be 2
        $journal.records[0].state | Should -BeExactly 'applied'
        $journal.records[0].exactIds.assignmentId | Should -BeExactly 'assignment-1'
        $journal.records[1].state | Should -BeExactly 'pending'
        $fresh = & $global:MaesterGrantTestPath @params
        { & $global:MaesterGrantTestPath @params -Apply -ApprovedPlanHash $fresh.planHash } | Should -Throw '*unresolved operations*'
        $global:MaesterGrantTestState.PostCount | Should -Be 2
      }
    }

    It 'does not infer an acknowledged receipt from later discovery when the response has no ID' {
      InModuleScope Maester-SetupHelpers {
        $global:MaesterGrantTestState.NoReceipt = $true
        $params = @{ TenantId = $global:MaesterGrantTestState.Tenant; PrincipalObjectId = $global:MaesterGrantTestState.Principal; AppRoleValues = @('Directory.Read.All'); OwnershipSession = $global:MaesterGrantJournalSession }
        $plan = & $global:MaesterGrantTestPath @params
        { & $global:MaesterGrantTestPath @params -Apply -ApprovedPlanHash $plan.planHash } | Should -Throw '*no exact assignment ID*'
        $journal = Get-MaesterOwnershipJournal -Session $global:MaesterGrantJournalSession
        $journal.records[0].state | Should -BeExactly 'pending'
        $journal.records[0].exactIds.Count | Should -Be 0
        $fresh = & $global:MaesterGrantTestPath @params
        { & $global:MaesterGrantTestPath @params -Apply -ApprovedPlanHash $fresh.planHash } | Should -Throw '*unresolved operations*'
        $global:MaesterGrantTestState.PostCount | Should -Be 1
      }
    }

    It 'checkpoints a mismatched response directly as conflict and stops later grants' {
      InModuleScope Maester-SetupHelpers {
        Mock Complete-MaesterOwnedOperation { throw 'A mismatched response must never become an applied receipt.' }
        $global:MaesterGrantTestState.WrongResponseTuple = $true
        $params = @{ TenantId = $global:MaesterGrantTestState.Tenant; PrincipalObjectId = $global:MaesterGrantTestState.Principal; AppRoleValues = @('Directory.Read.All', 'Reports.Read.All'); OwnershipSession = $global:MaesterGrantJournalSession }
        $plan = & $global:MaesterGrantTestPath @params
        { & $global:MaesterGrantTestPath @params -Apply -ApprovedPlanHash $plan.planHash } | Should -Throw '*response identity differs*'
        $journal = Get-MaesterOwnershipJournal -Session $global:MaesterGrantJournalSession
        $journal.records.Count | Should -Be 1
        $journal.records[0].state | Should -BeExactly 'conflict'
        $journal.records[0].exactIds.assignmentId | Should -BeExactly 'assignment-1'
        $global:MaesterGrantTestState.PostCount | Should -Be 1
      }
    }

    It 'blocks applying with a setup session from a different client than the journal' {
      InModuleScope Maester-SetupHelpers {
        Mock Get-MaesterGraphSetupClientId { '77777777-7777-4777-8777-777777777777' }
        $params = @{ TenantId = $global:MaesterGrantTestState.Tenant; PrincipalObjectId = $global:MaesterGrantTestState.Principal; AppRoleValues = @('Directory.Read.All'); OwnershipSession = $global:MaesterGrantJournalSession }
        $plan = & $global:MaesterGrantTestPath @params
        { & $global:MaesterGrantTestPath @params -Apply -ApprovedPlanHash $plan.planHash } | Should -Throw '*journal does not match*'
        $global:MaesterGrantTestState.PostCount | Should -Be 0
      }
    }

    It 'makes no remote write if durable intent cannot be saved' {
      InModuleScope Maester-SetupHelpers {
        Mock Start-MaesterOwnedOperation { throw 'Synthetic intent persistence failure.' }
        $params = @{ TenantId = $global:MaesterGrantTestState.Tenant; PrincipalObjectId = $global:MaesterGrantTestState.Principal; AppRoleValues = @('Directory.Read.All'); OwnershipSession = $global:MaesterGrantJournalSession }
        $plan = & $global:MaesterGrantTestPath @params
        { & $global:MaesterGrantTestPath @params -Apply -ApprovedPlanHash $plan.planHash } | Should -Throw '*intent persistence failure*'
        $global:MaesterGrantTestState.PostCount | Should -Be 0
        (Get-MaesterOwnershipJournal -Session $global:MaesterGrantJournalSession).records.Count | Should -Be 0
      }
    }

    It 'retains pending and stops immediately if response checkpointing fails' {
      InModuleScope Maester-SetupHelpers {
        Mock Complete-MaesterOwnedOperation { throw 'Synthetic response persistence failure.' }
        $params = @{ TenantId = $global:MaesterGrantTestState.Tenant; PrincipalObjectId = $global:MaesterGrantTestState.Principal; AppRoleValues = @('Directory.Read.All', 'Reports.Read.All'); OwnershipSession = $global:MaesterGrantJournalSession }
        $plan = & $global:MaesterGrantTestPath @params
        { & $global:MaesterGrantTestPath @params -Apply -ApprovedPlanHash $plan.planHash } | Should -Throw '*response persistence failure*'
        $journal = Get-MaesterOwnershipJournal -Session $global:MaesterGrantJournalSession
        $journal.records.Count | Should -Be 1
        $journal.records[0].state | Should -BeExactly 'pending'
        $global:MaesterGrantTestState.PostCount | Should -Be 1
      }
    }

    It 'keeps acknowledged identities when final visibility fails' {
      InModuleScope Maester-SetupHelpers {
        $global:MaesterGrantTestState.ReadbackVisible = $false
        $params = @{ TenantId = $global:MaesterGrantTestState.Tenant; PrincipalObjectId = $global:MaesterGrantTestState.Principal; AppRoleValues = @('Directory.Read.All'); OwnershipSession = $global:MaesterGrantJournalSession }
        $plan = & $global:MaesterGrantTestPath @params
        { & $global:MaesterGrantTestPath @params -Apply -ApprovedPlanHash $plan.planHash } | Should -Throw '*could not be verified*'
        $journal = Get-MaesterOwnershipJournal -Session $global:MaesterGrantJournalSession
        $journal.records[0].state | Should -BeExactly 'applied'
        $journal.records[0].exactIds.assignmentId | Should -BeExactly 'assignment-1'
      }
    }
  }

}
