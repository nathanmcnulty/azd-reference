BeforeAll {
    $modulePath = Join-Path $PSScriptRoot '../components/powershell/security-automation-runtime/Azd.SecurityAutomation.psm1'
    Import-Module $modulePath -Force

    function Invoke-SequentialBundleFixtureSetup {
        param([string]$Root, [string[]]$Order, [string]$Failure)
        $null = New-Item -ItemType Directory -Path $Root
        Set-Content -LiteralPath "$Root/runner.ps1" -Value @'
[CmdletBinding()]
param($InputPath,$OutputDirectory,$InvocationContext)
$inputRoot = Split-Path $InputPath
$own = Resolve-SecurityEvidencePath -Path $InputPath -InputDirectory $inputRoot -InvocationContext $InvocationContext
$evidence = Get-Content -LiteralPath $own -Raw | ConvertFrom-Json
$engine = Split-Path $OutputDirectory -Leaf
if ($engine -cne "azd-$($evidence.consumer)") { throw 'Evidence crossed the consumer boundary.' }
if ($InvocationContext['mode'] -cne 'Hosted') { throw 'Hosted mode was lost.' }
if ($env:SECURITY_EVIDENCE_ROOT -cne 'sequential-fixture-ambient') { throw 'Process environment was changed.' }
if ($evidence.priorPath) {
    $denied = $false
    try {
        $null = Resolve-SecurityEvidencePath -Path $evidence.priorPath -InputDirectory $inputRoot -InvocationContext $InvocationContext
    } catch {
        if ($_.Exception.Message -notlike '*escapes*') { throw }
        $denied = $true
    }
    if (-not $denied) { throw 'A previous invocation input path was accepted.' }
}
$report = @{consumer=$evidence.consumer;marker=$evidence.marker;pid=$PID;runspace=[runspace]::DefaultRunspace.InstanceId.ToString()
    invocation=$InvocationContext['invocationId'];evidenceRoot=$InvocationContext['evidenceRoot'];outputRoot=$OutputDirectory}
$report | ConvertTo-Json -Compress | Set-Content -LiteralPath (Join-Path $OutputDirectory 'report.json')
Write-Information -Tags 'ContextProbe' -MessageData $evidence.consumer
if ($evidence.fail) { throw "Injected consumer failure $engine" }
'@
        $solutions = @($Order | ForEach-Object {
            @{id="azd-$_";runner='runner.ps1';input="$_.json";runnerContractVersion='2.0'}
        })
        $configuration = Join-Path $Root 'config.json'
        @{schemaVersion='2.0';solutions=$solutions} | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $configuration
        $files = @('config.json','runner.ps1' | ForEach-Object {
            @{path=$_;sha256=(Get-FileHash -LiteralPath (Join-Path $Root $_)).Hash.ToLowerInvariant()}
        })
        $sourceCommits = @($solutions | ForEach-Object {
            @{solutionId=$_.id;sourceRevision=('a' * 40);runtimeRevision=('b' * 40)}
        })
        @{schemaVersion='1.0';files=$files;sourceCommits=$sourceCommits} |
            ConvertTo-Json -Depth 10 | Set-Content -LiteralPath "$Root/bundle-manifest.json"
        [pscustomobject]@{Directory=$Root;Configuration=$configuration;Order=$Order;Failure=$Failure}
    }
}

Describe 'Hosted consumers in a reused PowerShell runspace' {
    It 'keeps ordered consumers distinct: <First> then <Second>, combined <Combined>, failure <Fail>' -ForEach @(
        @{First='a';Second='b';Combined=$false;Fail=$false}
        @{First='b';Second='a';Combined=$false;Fail=$false}
        @{First='a';Second='b';Combined=$false;Fail=$true}
        @{First='b';Second='a';Combined=$false;Fail=$true}
        @{First='a';Second='b';Combined=$true;Fail=$false}
        @{First='b';Second='a';Combined=$true;Fail=$false}
        @{First='a';Second='b';Combined=$true;Fail=$true}
        @{First='b';Second='a';Combined=$true;Fail=$true}
    ) {
        $tag = [guid]::NewGuid().ToString('N')
        $firstFailure = if ($Fail -and $Combined) { $Second } elseif ($Fail) { $First } else { '' }
        $firstOrder = if ($Combined) { @($First,$Second) } else { @($First) }
        $secondOrder = if ($Combined) { @($First,$Second) } else { @($Second) }
        $one = Invoke-SequentialBundleFixtureSetup -Root (Join-Path $TestDrive "$tag-first") -Order $firstOrder -Failure $firstFailure
        $two = Invoke-SequentialBundleFixtureSetup -Root (Join-Path $TestDrive "$tag-second") -Order $secondOrder
        InModuleScope Azd.SecurityAutomation -Parameters @{Bundles=@($one,$two)} {
            param($Bundles)
            $script:probe = @{uploads=[Collections.Generic.List[object]]::new();inputs=[Collections.Generic.List[object]]::new()
                prior=$null;fail='';marker=''}
            Mock Invoke-SecurityBlobTransfer {
                param($Direction,$Path,$Blob,$Container)
                if ($Direction -ne 'Upload') {
                    if ($Container -cne 'evidence') { throw 'Unexpected evidence container.' }
                    $consumer = [IO.Path]::GetFileNameWithoutExtension($Blob)
                    @{consumer=$consumer;marker=$script:probe.marker;fail=($script:probe.fail -ceq $consumer);priorPath=$script:probe.prior} |
                        ConvertTo-Json -Compress | Set-Content -LiteralPath $Path
                    $script:probe.inputs.Add([pscustomobject]@{path=$Path;sha=(Get-FileHash -LiteralPath $Path).Hash.ToLowerInvariant()})
                } else {
                    if ($Container -cne 'reports') { throw 'Unexpected report container.' }
                    $script:probe.uploads.Add([pscustomobject]@{blob=$Blob;path=$Path;sha=(Get-FileHash -LiteralPath $Path).Hash.ToLowerInvariant()
                        data=(Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json)})
                }
            }
            $old = $env:SECURITY_EVIDENCE_ROOT
            $env:SECURITY_EVIDENCE_ROOT = 'sequential-fixture-ambient'
            try {
                $reports = @()
                for ($index=0; $index -lt $Bundles.Count; $index++) {
                    $bundle = $Bundles[$index]
                    $script:probe.fail = $bundle.Failure
                    $script:probe.marker = [guid]::NewGuid().ToString('N')
                    $previousUploads = $script:probe.uploads.Count
                    $previousInputs = $script:probe.inputs.Count
                    $argsForBundle = @{BundleRoot=$bundle.Directory;ConfigurationPath=$bundle.Configuration;Account='synthetic'}
                    $trace = $null
                    $failure = $null
                    try {
                        $result = Invoke-HostedSecurityBundle @argsForBundle -InformationVariable trace
                    } catch {
                        $failure = $_
                    }
                    $seenOrder = @($trace | Where-Object { $_.Tags -contains 'ContextProbe' } | ForEach-Object MessageData)
                    ($seenOrder -join ',') | Should -BeExactly ($bundle.Order -join ',')
                    if ($bundle.Failure) {
                        $failure.Exception.Message | Should -BeExactly "Injected consumer failure azd-$($bundle.Failure)"
                        $script:probe.uploads.Count | Should -Be $previousUploads
                    } else {
                        $failure | Should -BeNullOrEmpty
                        $result.solutionCount | Should -Be $bundle.Order.Count
                        $newUploads = @($script:probe.uploads | Select-Object -Skip $previousUploads)
                        $newUploads.Count | Should -Be ($bundle.Order.Count + 1)
                        $manifest = $newUploads[-1]
                        $manifest.blob | Should -BeExactly "$($result.runId)/completed.json"
                        $manifest.data.inputs.Count | Should -Be $bundle.Order.Count
                        $manifest.data.files.Count | Should -Be $bundle.Order.Count
                        $runReports = @()
                        foreach ($consumer in $bundle.Order) {
                            $upload = @($newUploads | Where-Object blob -CEQ "$($result.runId)/azd-$consumer/report.json")
                            $upload.Count | Should -Be 1
                            $report = $upload[0].data
                            $report.marker | Should -BeExactly $script:probe.marker
                            $report.consumer | Should -BeExactly $consumer
                            $report.pid | Should -Be $PID
                            $report.runspace | Should -BeExactly ([runspace]::DefaultRunspace.InstanceId.ToString())
                            $download = @($script:probe.inputs | Select-Object -Skip $previousInputs |
                                Where-Object { (Split-Path $_.path -Leaf) -ceq "$consumer.json" })
                            $download.Count | Should -Be 1
                            ($manifest.data.inputs | Where-Object path -CEQ "$consumer.json").sha256 | Should -BeExactly $download[0].sha
                            ($manifest.data.files | Where-Object path -CEQ "azd-$consumer/report.json").sha256 | Should -BeExactly $upload[0].sha
                            $runReports += $report
                        }
                        @($runReports.invocation | Select-Object -Unique).Count | Should -Be 1
                        @($runReports.outputRoot | Select-Object -Unique).Count | Should -Be $bundle.Order.Count
                        $reports += $runReports[0]
                    }
                    $script:probe.prior = $script:probe.inputs[$previousInputs].path
                    Test-Path -LiteralPath (Split-Path (Split-Path $script:probe.prior)) | Should -BeFalse
                    $env:SECURITY_EVIDENCE_ROOT | Should -BeExactly 'sequential-fixture-ambient'
                }
                @($script:probe.inputs | ForEach-Object {Split-Path $_.path} | Select-Object -Unique).Count | Should -Be 2
                if ($reports.Count -eq 2) {
                    $reports[0].invocation | Should -Not -Be $reports[1].invocation
                    $reports[0].outputRoot | Should -Not -Be $reports[1].outputRoot
                }
            } finally {
                $env:SECURITY_EVIDENCE_ROOT = $old
                Remove-Variable probe -Scope Script
            }
        }
    }
}
