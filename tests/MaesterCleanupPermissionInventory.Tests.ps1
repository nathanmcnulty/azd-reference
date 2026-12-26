# Exercise the production permission transport and journal. Other provider reads are synthetic.
BeforeAll {
  $hooks = Join-Path (Split-Path $PSScriptRoot -Parent) 'components/powershell/maester-azd-hooks'
  Import-Module (Join-Path $hooks 'Maester-OwnershipJournal.psm1')
  Import-Module (Join-Path $hooks 'Maester-InfrastructureOwnership.psm1')
  $cleanup = Import-Module (Join-Path $hooks 'Maester-PreDownCleanup.psm1') -Force -PassThru
  $transport = & $cleanup { (Get-Command Invoke-MaesterCleanupAdoRequest).ScriptBlock }
}
AfterAll {
  Remove-Variable AdoPermissionFixture -Scope Global -ErrorAction SilentlyContinue
  Remove-Module Maester-PreDownCleanup,Maester-OwnershipJournal,Maester-InfrastructureOwnership -Force -ErrorAction SilentlyContinue
}

Describe 'Owned <Resource> permission reads' -ForEach @(
  @{ Resource='endpoint'; Kind='AdoServiceConnection' }
  @{ Resource='repository'; Kind='AdoRepository' }
) {
  BeforeEach {
    $project = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
    $id = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
    $binding = @{
      environmentName='fixture'; solutionName='azure-devops'; adoOrganizationUrl='https://dev.azure.com/fixture'
      tenantId='11111111-1111-4111-8111-111111111111'; subscriptionId='22222222-2222-4222-8222-222222222222'
      setupClientId='33333333-3333-4333-8333-333333333333'
      resourceGroupId='/subscriptions/22222222-2222-4222-8222-222222222222/resourceGroups/fixture'
    }
    $parameters = @{ ProjectRoot=(Join-Path $TestDrive ([guid]::NewGuid().ToString())); Binding=$binding }
    $expected = @{organizationId='cccccccc-cccc-4ccc-8ccc-cccccccccccc';projectId=$project}
    if ($Resource -eq 'endpoint') {
      $expected.scope = $binding.resourceGroupId
      $exact = @{serviceConnectionId=$id}
      $permissionId = $id
    } else {
      $exact = @{repositoryId=$id}
      $permissionId = "$project.$id"
    }
    $null = [IO.Directory]::CreateDirectory($parameters.ProjectRoot)
    $session = Open-MaesterOwnershipJournal @parameters
    try {
      $record = Start-MaesterOwnedOperation -Session $session -Key "$Resource/create" -Kind $Kind -PlanHash ('a'*64) -Ownership Created -Expected $expected
      $null = Complete-MaesterOwnedOperation -Session $session -OperationId $record.operationId -ExactIds $exact
      $journalPath = $session.JournalPath
    } finally { $session.Dispose() }
    $originalHash = (Get-FileHash -LiteralPath $journalPath).Hash
    $valid = '{"resource":{"type":"' + $Resource + '","id":"' + $permissionId + '"},"allPipelines":{"authorized":false},"pipelines":[{"id":37,"authorized":false}]}'
    $global:AdoPermissionFixture = $f = @{
      Transport=$transport; Project=$project; Id=$id; Valid=$valid; Reads=0; FailAt=1; Deletes=0; Present=$true; AbsenceReads=0
      Uri="https://dev.azure.com/fixture/$project/_apis/pipelines/pipelinepermissions/$Resource/$permissionId`?api-version=7.1-preview.1"
      Reply=@{StatusCode=200;Headers=@{};Content=$valid}
    }
    Mock Assert-MaesterCleanupArmAuthority -ModuleName Maester-PreDownCleanup {}
    Mock Initialize-MaesterCleanupGraph -ModuleName Maester-PreDownCleanup { @{clientIds=@();objectIds=@()} }
    Mock Initialize-MaesterCleanupExchange -ModuleName Maester-PreDownCleanup {}
    Mock Import-Module -ModuleName Maester-PreDownCleanup {}
    Mock Test-MaesterInfrastructureOwnership -ModuleName Maester-PreDownCleanup {
      @{SafeToDelete=$true;PlanHash=$null;OwnedResourceIds=@();PresentOwnedLockIds=@()}
    }
    Mock Unlock-MaesterInfrastructureLocks -ModuleName Maester-PreDownCleanup { throw 'Unexpected unlock.' }
    Mock Get-AzCliAccessToken -ModuleName Maester-PreDownCleanup { 'synthetic' }
    Mock Invoke-RestMethod -ModuleName Maester-PreDownCleanup { throw 'Unexpected REST request.' }
    Mock Invoke-WebRequest -ModuleName Maester-PreDownCleanup {
      $state = $global:AdoPermissionFixture
      if ($Uri -cne $state.Uri -or $Method -ne 'GET' -or $MaximumRedirection -ne 0 -or -not $SkipHttpErrorCheck) {
        throw 'Unexpected permission request.'
      }
      $state.Reads++
      if ($state.Reads -eq $state.FailAt) { return $state.Reply }
      return @{StatusCode=200;Headers=@{};Content=$state.Valid}
    }
    Mock Invoke-MaesterCleanupAdoRequest -ModuleName Maester-PreDownCleanup {
      $state = $global:AdoPermissionFixture
      if ($Path -like '*/pipelinepermissions/*') { return & $state.Transport $Binding $Method $Path }
      if ($Method -eq 'DELETE') {
        $state.Deletes++
        $state.Present=$false
        return @{StatusCode=204;Value=$null}
      }
      if ($Path -like '/_apis/connectionData?*') { return @{StatusCode=200;Value=@{instanceId='cccccccc-cccc-4ccc-8ccc-cccccccccccc'}} }
      if ($Path -like '/_apis/projects/*') { return @{StatusCode=200;Value=@{id=$state.Project}} }
      if ($Path -match '/(refs|pullrequests|definitions)\?') { return @{StatusCode=200;Value=@{value=@()}} }
      if (-not $state.Present) { $state.AbsenceReads++; return @{StatusCode=404;Value=$null} }
      if ($Path -like '*/git/repositories/*') { return @{StatusCode=200;Value=@{id=$state.Id;project=@{id=$state.Project}}} }
      if ($Path -notlike '*/serviceendpoint/endpoints/*') { throw 'Unexpected cleanup route.' }
      return @{StatusCode=200;Value=@{
        id=$state.Id;type='AzureRM';url='https://management.azure.com/';isShared=$false;isReady=$true
        data=@{subscriptionId=$Binding.subscriptionId;isDraft=$true}
        authorization=@{scheme='WorkloadIdentityFederation';parameters=@{tenantid=$Binding.tenantId;scope=$Binding.resourceGroupId}}
        serviceEndpointProjectReferences=@(@{projectReference=@{id=$state.Project}})
      }}
    }
  }

  It 'rejects <Damage> at preview and keeps the applied receipt' -ForEach @(
    @{Damage='partial';Status=206}
    @{Damage='missing';Status=404}
    @{Damage='redirect';Status=302}
    @{Damage='empty continuation';Header=@{'X-Ms-ContinuationToken'=@()}}
    @{Damage='null continuation';Header=@{'x-ms-continuationtoken'=$null}}
    @{Damage='empty range';Header=@{'content-RANGE'=''}}
    @{Damage='partial range';Header=@{'Content-Range'='bytes 0-1/3'}}
    @{Damage='null token';Extra='"CONTINUATIONToken":null'}
    @{Damage='empty token';Extra='"continuationToken":""'}
    @{Damage='null link';Extra='"NextLink":null'}
    @{Damage='empty OData link';Extra='"@odata.nextLink":""'}
    @{Damage='null error';Extra='"error":null'}
    @{Damage='empty errors';Extra='"ERRORS":[]'}
    @{Damage='duplicate root';Extra='"pipelines":[]'}
    @{Damage='duplicate nested';Row='{"id":1,"ID":2,"authorized":false}'}
    @{Damage='invalid deny';Row='{"id":0,"authorized":false}'}
    @{Damage='malformed deny';Row='{"id":1,"authorized":"false"}'}
    @{Damage='repeated deny';Row='{"id":1,"authorized":false},{"id":1,"authorized":false}'}
    @{Damage='wrong id'}
    @{Damage='array wrapper'}
    @{Damage='invalid JSON'}
  ) {
    if ($Status) { $f.Reply.StatusCode = $Status }
    if ($Header) { $f.Reply.Headers = $Header }
    if ($Extra) { $f.Reply.Content = '{' + $Extra + ',' + $valid.Substring(1) }
    if ($Row) { $f.Reply.Content = $valid.Replace('{"id":37,"authorized":false}', $Row) }
    if ($Damage -eq 'wrong id') { $f.Reply.Content = $valid.Replace($permissionId,'other') }
    if ($Damage -eq 'array wrapper') { $f.Reply.Content = "[$valid]" }
    if ($Damage -eq 'invalid JSON') { $f.Reply.Content = '{' }
    { Invoke-MaesterOwnedCleanupPostDown @parameters -PreviewOnly } | Should -Throw '*pipeline-permissions inventory*'
    $f.Reads | Should -Be 1
    $f.Deletes | Should -Be 0
    (Get-FileHash -LiteralPath $journalPath).Hash | Should -BeExactly $originalHash
  }

  It 'stops before infrastructure unlock on incomplete permissions' {
    $f.Reply.Content = '{"continuationToken":null,' + $valid.Substring(1)
    { Test-MaesterOwnedCleanupPreDown @parameters } | Should -Throw '*pipeline-permissions inventory*'
    $f.Reads | Should -Be 1
    Should -Invoke Test-MaesterInfrastructureOwnership -ModuleName Maester-PreDownCleanup -Times 0 -Exactly
    Should -Invoke Unlock-MaesterInfrastructureLocks -ModuleName Maester-PreDownCleanup -Times 0 -Exactly
    $f.Deletes | Should -Be 0
    (Get-FileHash -LiteralPath $journalPath).Hash | Should -BeExactly $originalHash
  }

  It 'refuses <Damage> only on the last read before DELETE' -ForEach @(
    @{Damage='null continuation'}, @{Damage='partial status'}, @{Damage='null range'}, @{Damage='duplicate field'}
  ) {
    $plan = Invoke-MaesterOwnedCleanupPostDown @parameters -PreviewOnly
    $f.FailAt = 3 # approved plan rebuild is read 2
    switch ($Damage) {
      'null continuation' { $f.Reply.Content = '{"continuationToken":null,' + $valid.Substring(1) }
      'partial status' { $f.Reply.StatusCode = 206 }
      'null range' { $f.Reply.Headers = @{'content-range'=$null} }
      'duplicate field' { $f.Reply.Content = $valid.Replace('"id":37','"id":36,"id":37') }
    }
    { Invoke-MaesterOwnedCleanupPostDown @parameters -ApprovedPlanHash $plan.PlanHash } | Should -Throw '*pipeline-permissions inventory*'
    $f.Reads | Should -Be 3
    $f.Deletes | Should -Be 0
    (Get-FileHash -LiteralPath $journalPath).Hash | Should -BeExactly $originalHash
  }

  It 'accepts an exact denied row and verifies absence independently after one delete' {
    (Test-MaesterOwnedCleanupPreDown @parameters -PlanOnly).ExternalDeletionAttempted | Should -BeFalse
    $plan = Invoke-MaesterOwnedCleanupPostDown @parameters -PreviewOnly
    (Invoke-MaesterOwnedCleanupPostDown @parameters -ApprovedPlanHash $plan.PlanHash).Completed | Should -BeTrue
    $f.Reads | Should -Be 4
    $f.Deletes | Should -Be 1
    $f.AbsenceReads | Should -Be 1
    (Invoke-MaesterOwnedCleanupPostDown @parameters).DeletedOperationCount | Should -Be 0
  }
}
