BeforeAll {
  $folder = "$PSScriptRoot/../components/powershell/maester-azd-hooks"
  $helper = Import-Module "$folder/Maester-SetupHelpers.psm1" -Force -PassThru
  $grant = "$folder/Grant-MaesterGraphPermissions.ps1"
  $request = @{
    PlannerMode='FunctionReview'; FunctionContractId='function-app/maester/2.2.0/v1'
    MaesterVersion='2.2.0'; PermissionProfile='Minimal'; AppRoleValues=@('Policy.Read.All')
    TenantId='11111111-1111-4111-8111-111111111111'; PrincipalObjectId='22222222-2222-4222-8222-222222222222'
    FunctionReviewSha256='a'*64; FunctionOwnershipId='33333333-3333-4333-8333-333333333333'
    FunctionResourceId='/subscriptions/44444444-4444-4444-8444-444444444444/resourceGroups/rg-fixture/providers/Microsoft.Web/sites/func-fixture'
  }
}
AfterAll { Remove-Module -ModuleInfo $helper -Force }
Describe 'Explicit Function 2.2.0 contract' {
  It 'keeps the five selected reads and optional mail isolated from <_>' -ForEach 'Minimal','Extended' {
    $roleSet=Get-MaesterFunction22Contract -PermissionProfile $_
    $roleSet.roles.Count | Should -Be 5
    $roleSet.roles['Organization.Read.All'] | Should -BeExactly '498476ce-e0fe-48b0-b801-37ba7e2685c6'
    $roleSet.roles['Policy.Read.DeviceConfiguration'] | Should -BeExactly 'bdba4817-6ba1-4a7c-8a01-be9bc7c242dd'
    $roleSet.roles['SecurityIdentitiesHealth.Read.All'] | Should -BeExactly 'f8dcd971-5d83-4e1e-aa95-ef44611ad351'
    $roleSet.roles['Policy.Read.All'] | Should -BeExactly '246dd0d5-5bd0-4def-940b-0421030a5b68'
    $roleSet.roles['DirectoryRecommendations.Read.All'] | Should -BeExactly 'ae73097b-cb2a-4447-b064-5d80f6093921'
    (Get-MaesterFunction22Contract -PermissionProfile $_ -IncludeMailSend $true).roles['Mail.Send'] | Should -BeExactly 'b633e1c5-b582-4048-a93e-9f11b44c7e96'
    { & $grant -TenantId $request.TenantId -PrincipalObjectId $request.PrincipalObjectId -MaesterVersion 2.2.0 -PermissionProfile $roleSet.profile -AppRoleValues Organization.Read.All } | Should -Throw '*outside the selected*'
  }
  It 'never requests the common scope union' {
    @(Get-MaesterFunctionSetupScopes) | Should -Be @('Application.Read.All')
    @(Get-MaesterFunctionSetupScopes -Apply) | Should -Be @('Application.Read.All','AppRoleAssignment.ReadWrite.All')
    @(Get-MaesterSetupScopes) | Should -Contain 'Directory.Read.All'
  }
  It 'requires verified Function access without shared session fallback' {
    { & $grant @request } | Should -Throw '*existing verified session for the selected mode*'
    { & $grant @request -Apply } | Should -Throw '*planner mode*'
    $apply=$request.Clone()
    $apply.PlannerMode='FunctionApply'
    { & $grant @apply -Apply } | Should -Throw '*journal*'
    $apply.Remove('PlannerMode')
    { & $grant @apply } | Should -Throw '*planner mode*'
  }
  It 'rejects <field> before Graph' -ForEach @(
    @{field='FunctionContractId';bad='wrong';reason='*contract identity*'}
    @{field='MaesterVersion';bad='2.3.0';reason='*invalid Function*'}
    @{field='TargetType';bad='FederatedApplication';reason='*invalid Function*'}
    @{field='PermissionProfile';bad='Full';reason='*Minimal or Extended*'}
    @{field='AppRoleValues';bad='Mail.Send';reason='*outside the selected*'}
    @{field='AppRoleValues';bad='Directory.Read.All';reason='*outside the selected*'}
    @{field='FunctionResourceId';bad='/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg/providers/Microsoft.Web/sites/func';reason='*invalid Function*'}
    @{field='AppRoleValues';bad=@();reason='*invalid Function*'}
    @{field='IncludeReportSettingsWrite';bad=$true;reason='*invalid Function*'}
  ) {
    $invalid=$request.Clone()
    $invalid[$field]=$bad
    { & $grant @invalid } | Should -Throw $reason
  }
}
