BeforeAll {
    Import-Module (Join-Path $PSScriptRoot '../components/powershell/security-automation-runtime/Azd.SecurityAutomation.psm1') -Force
    $script:originalEndpoint = $env:IDENTITY_ENDPOINT
    $script:originalHeader = $env:IDENTITY_HEADER
    $env:IDENTITY_ENDPOINT = 'http://127.0.0.1:8080/msi/token'
    $env:IDENTITY_HEADER = 'synthetic-fixture'

    function Invoke-ReportBundleFixtureSetup {
        param([string]$Root, [string[]]$Labels)
        New-Item -ItemType Directory -Path $Root | Out-Null
        @'
param($InputPath, $OutputDirectory, $InvocationContext)
$bytes = [IO.File]::ReadAllBytes($InputPath)
[IO.File]::WriteAllBytes((Join-Path $OutputDirectory 'review.json'), $bytes)
[IO.File]::WriteAllText((Join-Path $OutputDirectory 'receipt.txt'), 'synthetic review')
'@ | Set-Content -LiteralPath (Join-Path $Root 'runner.ps1')
        $solutions = @(foreach ($label in $Labels) {
            @{ id = "azd-$label"; input = "$label.json"; runner = 'runner.ps1'; runnerContractVersion = '2.0' }
        })
        @{ schemaVersion = '2.0'; solutions = $solutions } | ConvertTo-Json -Depth 5 |
            Set-Content -LiteralPath (Join-Path $Root 'config.json')
        $files = @(foreach ($name in 'config.json', 'runner.ps1') {
            @{ path = $name; sha256 = (Get-FileHash (Join-Path $Root $name)).Hash.ToLowerInvariant() }
        })
        $sources = @(foreach ($solution in $solutions) {
            @{ solutionId = $solution.id; sourceRevision = ('a' * 40); runtimeRevision = ('b' * 40) }
        })
        @{ schemaVersion = '1.0'; files = $files; sourceCommits = $sources } | ConvertTo-Json -Depth 5 |
            Set-Content -LiteralPath (Join-Path $Root 'bundle-manifest.json')
    }

    function Invoke-ReportFixture {
        param([string]$Account, [string]$Root, [string]$Principal)
        $script:reportTransport.Principal = $Principal
        Invoke-HostedSecurityBundle -BundleRoot $Root -ConfigurationPath (Join-Path $Root 'config.json') -Account $Account
    }

    function Read-PrivateBlob {
        param([string]$Account, [string]$Blob, [string]$Role)
        $script:reportTransport.Principal = $Role
        $scratch = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        Invoke-SecurityBlobTransfer -Account $Account -Container reports -Blob $Blob -Path $scratch
        return ,([IO.File]::ReadAllBytes($scratch))
    }

    function Get-ContentSha {
        param([byte[]]$Bytes)
        return [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($Bytes)).ToLowerInvariant()
    }

    function Confirm-ReportEvidence {
        param([string]$Account, [string]$RunId, [string]$Root, [string[]]$ExpectedFiles, [string]$Role)
        $content = Read-PrivateBlob $Account "$RunId/completed.json" $Role
        $marker = [Text.Encoding]::UTF8.GetString($content) | ConvertFrom-Json
        if ($marker.runId -cne $RunId -or $marker.status -cne 'complete' -or $marker.schemaVersion -cne '1.0') {
            throw 'Completion marker does not bind the expected run.'
        }
        if ($marker.bundleManifestSha256 -cne (Get-FileHash (Join-Path $Root 'bundle-manifest.json')).Hash.ToLowerInvariant()) {
            throw 'Wrong bundle provenance.'
        }
        $expected = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach ($entry in $ExpectedFiles) { $null = $expected.Add($entry) }
        $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
        foreach ($entry in $marker.files) {
            if (-not $seen.Add($entry.path) -or -not $expected.Contains($entry.path)) { throw 'Unexpected report manifest path.' }
            if ((Get-ContentSha (Read-PrivateBlob $Account "$RunId/$($entry.path)" $Role)) -cne $entry.sha256) {
                throw 'Report bytes do not match the completion marker.'
            }
        }
        if (-not $expected.SetEquals($seen)) { throw 'Incomplete report manifest.' }
        return $marker
    }
}

AfterAll {
    $env:IDENTITY_ENDPOINT = $script:originalEndpoint
    $env:IDENTITY_HEADER = $script:originalHeader
    Remove-Module Azd.SecurityAutomation -ErrorAction SilentlyContinue
}

Describe 'Maintained hosted report publication through the actual Blob client' {
    BeforeEach {
        $script:reportTransport = @{
            Principal = ''
            Blobs = @{}
            Calls = [Collections.Generic.List[object]]::new()
            FailBeforePut = 0
            LoseMarkerResponse = $false
            PutCount = 0
        }
        foreach ($account in 'sharedhost','isolateda','isolatedb') {
            foreach ($label in 'alpha','beta') {
                $script:reportTransport.Blobs["$account/evidence/$label.json"] =
                    [Text.Encoding]::UTF8.GetBytes(("{0}/{1}" -f $account,$label))
            }
        }
        Mock Invoke-RestMethod -ModuleName Azd.SecurityAutomation {
            if ($Uri -notlike 'http://127.0.0.1:8080/msi/token?resource=https%3A%2F%2Fstorage.azure.com%2F*' -or
                $Headers['X-IDENTITY-HEADER'] -cne 'synthetic-fixture' -or $MaximumRedirection -ne 0) {
                throw 'Unexpected token request.'
            }
            @{ access_token = "fixture-$($script:reportTransport.Principal)" }
        }
        Mock Invoke-WebRequest -ModuleName Azd.SecurityAutomation {
            $model = $script:reportTransport
            $endpoint = [uri]$Uri
            $segments = [uri]::UnescapeDataString($endpoint.AbsolutePath.TrimStart('/')).Split('/', 2)
            $account = $endpoint.Host.Split('.')[0]
            $container, $blob = $segments
            $operation = if ($InFile) { 'PUT' } else { 'GET' }
            if ($endpoint.Scheme -cne 'https' -or $endpoint.Host -cne "$account.blob.core.windows.net" -or
                $endpoint.Query -or $MaximumRedirection -ne 0 -or $Headers['x-ms-version'] -cne '2023-11-03') {
                throw 'Unexpected blob endpoint or transport.'
            }
            $principal = ([string]$Headers.Authorization).Replace('Bearer fixture-', '')
            $worker = @{ sharedhost = 'shared'; isolateda = 'worker-a'; isolatedb = 'worker-b' }[$account]
            $reader = @{ sharedhost = 'reviewer-shared'; isolateda = 'reviewer-a'; isolatedb = 'reviewer-b' }[$account]
            $allowed = ($principal -ceq $worker -and $container -cin @('evidence','reports') -and
                       ($operation -ceq 'GET' -or $container -ceq 'reports')) -or
                       ($principal -ceq $reader -and $operation -ceq 'GET' -and $container -ceq 'reports')
            $model.Calls.Add([pscustomobject]@{ Account=$account; Container=$container; Blob=$blob; Method=$operation; Allowed=$allowed })
            if (-not $allowed) { throw 'Synthetic storage denies this access.' }
            $key = "$account/$container/$blob"
            if ($operation -eq 'GET') {
                if (-not $model.Blobs.ContainsKey($key)) { throw 'Synthetic blob missing.' }
                [IO.File]::WriteAllBytes($OutFile, $model.Blobs[$key])
            } else {
                if ($Headers['x-ms-blob-type'] -cne 'BlockBlob' -or [string]$Method -ine 'Put') { throw 'Expected BlockBlob PUT.' }
                $model.PutCount++
                if ($model.FailBeforePut -eq $model.PutCount) { throw 'Synthetic pre-commit failure.' }
                $model.Blobs[$key] = [IO.File]::ReadAllBytes($InFile)
                if ($model.LoseMarkerResponse -and $blob.EndsWith('/completed.json')) { throw 'Synthetic acknowledgement lost after commit.' }
            }
        }
    }

    It 'writes both engines under one run prefix, verifies private bytes and publishes the marker last' {
        $root = Join-Path $TestDrive 'shared'
        Invoke-ReportBundleFixtureSetup $root @('alpha','beta')
        $result = Invoke-ReportFixture sharedhost $root shared
        $expectedFiles = @('azd-alpha/review.json','azd-alpha/receipt.txt','azd-beta/review.json','azd-beta/receipt.txt')
        $writes = @($script:reportTransport.Calls | Where-Object Method -eq 'PUT')
        $writes.Count | Should -Be 5
        $writes[-1].Blob | Should -BeExactly "$($result.runId)/completed.json"
        ($writes | Where-Object { $_.Container -cne 'reports' -or $_.Blob -cnotlike "$($result.runId)/*" }).Count | Should -Be 0
        $marker = Confirm-ReportEvidence sharedhost $result.runId $root $expectedFiles reviewer-shared
        $marker.sourceCommits.solutionId | Should -Contain 'azd-alpha'
        $marker.sourceCommits.solutionId | Should -Contain 'azd-beta'
        foreach ($label in 'alpha','beta') {
            ($marker.inputs | Where-Object path -ceq "$label.json").sha256 |
                Should -BeExactly (Get-ContentSha $script:reportTransport.Blobs["sharedhost/evidence/$label.json"])
            [Text.Encoding]::UTF8.GetString((Read-PrivateBlob sharedhost "$($result.runId)/azd-$label/review.json" shared)) |
                Should -BeExactly "sharedhost/$label"
        }
    }

    It 'preserves distinct storage destinations and denies cross-host reads and writes in both directions' {
        $aRoot = Join-Path $TestDrive 'only-a'
        $bRoot = Join-Path $TestDrive 'only-b'
        Invoke-ReportBundleFixtureSetup $aRoot @('alpha')
        Invoke-ReportBundleFixtureSetup $bRoot @('beta')
        $a = Invoke-ReportFixture isolateda $aRoot worker-a
        $b = Invoke-ReportFixture isolatedb $bRoot worker-b
        $a.runId | Should -Not -BeExactly $b.runId
        $null = Confirm-ReportEvidence isolateda $a.runId $aRoot @('azd-alpha/review.json','azd-alpha/receipt.txt') reviewer-a
        $null = Confirm-ReportEvidence isolatedb $b.runId $bRoot @('azd-beta/review.json','azd-beta/receipt.txt') reviewer-b
        $path = Join-Path $TestDrive 'attempt.txt'
        Set-Content -LiteralPath $path -Value 'attempt'
        foreach ($pair in @(
                @{ Account='isolateda'; Run=$a.runId; Other='worker-b'; OtherReader='reviewer-b'; OwnReader='reviewer-a' },
                @{ Account='isolatedb'; Run=$b.runId; Other='worker-a'; OtherReader='reviewer-a'; OwnReader='reviewer-b' })) {
            $blob = "$($pair.Run)/completed.json"
            $before = Get-ContentSha $script:reportTransport.Blobs["$($pair.Account)/reports/$blob"]
            foreach ($role in @($pair.Other, $pair.OtherReader, 'ungranted')) {
                { Read-PrivateBlob $pair.Account $blob $role } | Should -Throw '*Download failed*'
            }
            foreach ($role in @($pair.Other, $pair.OwnReader)) {
                $script:reportTransport.Principal = $role
                { Invoke-SecurityBlobTransfer -Account $pair.Account -Container reports -Blob $blob -Path $path -Direction Upload } |
                    Should -Throw '*Upload failed*'
            }
            (Get-ContentSha $script:reportTransport.Blobs["$($pair.Account)/reports/$blob"]) | Should -BeExactly $before
        }
    }

    It 'leaves only uncommitted output after a partial upload and preserves an earlier completed run' {
        $root = Join-Path $TestDrive 'partial'
        Invoke-ReportBundleFixtureSetup $root @('alpha')
        $older = Invoke-ReportFixture isolateda $root worker-a
        $script:reportTransport.FailBeforePut = $script:reportTransport.PutCount + 2
        { Invoke-ReportFixture isolateda $root worker-a } | Should -Throw '*Upload failed*'
        $paths = @($script:reportTransport.Blobs.Keys | Where-Object { $_ -like 'isolateda/reports/*' -and $_ -notlike "*/$($older.runId)/*" })
        $paths.Count | Should -Be 1
        $paths[0] | Should -Not -BeLike '*/completed.json'
        $null = Confirm-ReportEvidence isolateda $older.runId $root @('azd-alpha/review.json','azd-alpha/receipt.txt') reviewer-a
    }

    It 'can verify committed bytes after an accepted marker write whose response was lost' {
        $root = Join-Path $TestDrive 'lost'
        Invoke-ReportBundleFixtureSetup $root @('alpha')
        $script:reportTransport.LoseMarkerResponse = $true
        { Invoke-ReportFixture isolateda $root worker-a } | Should -Throw '*Upload failed*'
        $markerPut = @($script:reportTransport.Calls | Where-Object { $_.Method -eq 'PUT' -and $_.Blob -like '*/completed.json' })
        $markerPut.Count | Should -Be 1
        $runId = $markerPut[0].Blob.Split('/')[0]
        $null = Confirm-ReportEvidence isolateda $runId $root @('azd-alpha/review.json','azd-alpha/receipt.txt') reviewer-a
    }

    It 'refuses offline readback of tampered, missing or foreign-prefix completion data' {
        $root = Join-Path $TestDrive 'readback'
        Invoke-ReportBundleFixtureSetup $root @('alpha')
        $run = Invoke-ReportFixture isolateda $root worker-a
        $files = @('azd-alpha/review.json','azd-alpha/receipt.txt')
        $key = "isolateda/reports/$($run.runId)/azd-alpha/review.json"
        $original = $script:reportTransport.Blobs[$key]
        $script:reportTransport.Blobs[$key] = [byte[]](1,2,3)
        { Confirm-ReportEvidence isolateda $run.runId $root $files reviewer-a } | Should -Throw '*bytes do not match*'
        $script:reportTransport.Blobs.Remove($key)
        { Confirm-ReportEvidence isolateda $run.runId $root $files reviewer-a } | Should -Throw '*Download failed*'
        $script:reportTransport.Blobs[$key] = $original
        $script:reportTransport.Blobs['isolateda/reports/foreign/completed.json'] =
            $script:reportTransport.Blobs["isolateda/reports/$($run.runId)/completed.json"]
        { Confirm-ReportEvidence isolateda foreign $root $files reviewer-a } | Should -Throw '*does not bind*'
    }
}
