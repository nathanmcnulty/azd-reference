Describe 'Deployment receipt writer' {
    BeforeAll {
        $script:repoRoot = Split-Path $PSScriptRoot -Parent
        $script:modulePath = Join-Path $script:repoRoot 'components/powershell/deployment-receipt/Azd.DeploymentReceipt.psd1'
        $script:schemaPath = Join-Path $script:repoRoot 'schemas/deployment-receipt.schema.json'
        Import-Module $script:modulePath -Force
        $script:evidenceBinding = @{
            project = @{ id = 'project-example'; environment = 'dev' }
            target = @{ azureCloud = 'AzureCloud'; tenantId = '00000000-0000-0000-0000-000000000000'; subscriptionId = '11111111-1111-1111-1111-111111111111'; resourceGroup = 'rg-example-dev' }
            source = @{ templateId = 'example'; revision = '0123456789abcdef0123456789abcdef01234567'; contractDigest = ('a' * 64) }
            operation = @{ id = '22222222-2222-2222-2222-222222222222'; kind = 'up' }
        }
    }

    It 'creates plan receipts with no applied actions' {
        $receipt = New-AzdDeploymentReceipt -Template example -TemplateVersion 0.1.0 -Mode plan -Skipped 2 -Details @{ feature = 'example' }

        $receipt.schemaVersion | Should -Be '1.0'
        $receipt.mode | Should -Be 'plan'
        $receipt.summary.applied | Should -Be 0
        $receipt.summary.skipped | Should -Be 2
        { New-AzdDeploymentReceipt -Template example -TemplateVersion 0.1.0 -Mode plan -Applied 1 } | Should -Throw '*cannot report applied*'

        $caseFolded = New-AzdDeploymentReceipt -Template example -TemplateVersion 0.1.0 -Mode Plan
        $caseFolded.mode | Should -Be 'plan'
        Write-AzdDeploymentReceipt -Receipt $caseFolded -RepositoryRoot $TestDrive -OutputPath 'reports/case-folded-plan.json' -SchemaPath $script:schemaPath | Should -Be 'reports/case-folded-plan.json'
    }

    It 'writes an atomic schema-valid enforce receipt to the producer-owned default path' {
        $receipt = New-AzdDeploymentReceipt -Template example -TemplateVersion 0.1.0 -Mode enforce -Applied 1 `
            -Artifacts 'reports/deployment-validation.json' -OperationalActions 'Prove live delivery.' -Details @{ feature = 'example' }

        $relative = Write-AzdDeploymentReceipt -Receipt $receipt -RepositoryRoot $TestDrive -SchemaPath $script:schemaPath
        $relative | Should -Be 'reports/deployment-receipt.json'
        $path = Join-Path $TestDrive $relative
        Test-Path -LiteralPath $path | Should -BeTrue
        (Get-Content -LiteralPath $path -Raw | Test-Json -SchemaFile $script:schemaPath -ErrorAction Stop) | Should -BeTrue
    }

    It 'emits bounded schema 1.1 management evidence without replacing other details' {
        $receipt = New-AzdDeploymentReceipt -Template example -TemplateVersion 0.2.0 -Mode enforce -Applied 1 `
            -Details @{ feature = 'kept' } -EvidenceClass resourceMutation -EvidenceBinding $script:evidenceBinding `
            -ManagementNextActions @(@{ code = 'verifyResources'; owner = 'subscriptionOwner'; priority = 'required' })

        $receipt.schemaVersion | Should -Be '1.1'
        $receipt.details.feature | Should -Be 'kept'
        $receipt.details.azdManagementEvidence.evidenceClass | Should -Be 'resourceMutation'
        $receipt.details.azdManagementEvidence.nextActions[0].code | Should -Be 'verifyResources'
        Write-AzdDeploymentReceipt -Receipt $receipt -RepositoryRoot $TestDrive -OutputPath 'reports/bound.json' -SchemaPath $script:schemaPath | Should -Be 'reports/bound.json'

        $receipt.details.azdManagementEvidence.binding.operation.kind = 'cleanup'
        { Write-AzdDeploymentReceipt -Receipt $receipt -RepositoryRoot $TestDrive -OutputPath 'reports/mismatched.json' -SchemaPath $script:schemaPath } | Should -Throw '*does not satisfy*'
    }

    It 'emits schema 1.2 only for source-bound payload readback after a completed deployment' {
        $generatedAt = [datetimeoffset]::Parse('2026-11-15T00:00:00Z')
        $lastSuccessfulAt = [datetimeoffset]::Parse('2026-11-14T23:58:00Z')
        $receipt = New-AzdDeploymentReceipt -Template example -TemplateVersion 0.4.0 -Mode enforce -GeneratedAt $generatedAt -Applied 1 `
            -Artifacts 'reports/payload-readback.json' -EvidenceClass resourceMutation -EvidenceBinding $script:evidenceBinding `
            -LastSuccessfulDeploymentAt $lastSuccessfulAt -PayloadReadbackVerified -ComponentLockStatus verified -ComponentLockSha256 ('b' * 64) `
            -PayloadReadbackArtifact 'reports/payload-readback.json' -PayloadReadbackSha256 ('c' * 64)

        $receipt.schemaVersion | Should -Be '1.2'
        $receipt.details.azdDeploymentProvenance.payloadReadbackStatus | Should -Be 'verified'
        $receipt.details.azdDeploymentProvenance.sourceRevision | Should -Be '0123456789abcdef0123456789abcdef01234567'
        $receipt.details.azdDeploymentProvenance.deploymentId | Should -Be '22222222-2222-2222-2222-222222222222'
        $receipt.details.azdDeploymentProvenance.lastSuccessfulDeploymentAt | Should -Be '2026-11-14T23:58:00.0000000Z'
        Write-AzdDeploymentReceipt -Receipt $receipt -RepositoryRoot $TestDrive -OutputPath 'reports/provenance.json' -SchemaPath $script:schemaPath | Should -Be 'reports/provenance.json'

        $receipt.details.azdDeploymentProvenance.sourceRevision = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
        { Write-AzdDeploymentReceipt -Receipt $receipt -RepositoryRoot $TestDrive -OutputPath 'reports/mismatched-provenance.json' -SchemaPath $script:schemaPath } | Should -Throw '*does not match the evidence binding*'
    }

    It 'preserves unknown component-lock state and rejects unsupported provenance claims' {
        $receipt = New-AzdDeploymentReceipt -Template example -TemplateVersion 0.4.0 -Mode enforce -Applied 1 `
            -Artifacts 'reports/payload-readback.json' -EvidenceClass resourceMutation -EvidenceBinding $script:evidenceBinding `
            -LastSuccessfulDeploymentAt ([datetimeoffset]::Parse('2026-11-14T23:58:00Z')) -PayloadReadbackVerified -ComponentLockStatus unknown `
            -PayloadReadbackArtifact 'reports/payload-readback.json' -PayloadReadbackSha256 ('c' * 64)
        $receipt.schemaVersion | Should -Be '1.2'
        $receipt.details.azdDeploymentProvenance.componentLockStatus | Should -Be 'unknown'
        $receipt.details.azdDeploymentProvenance.componentLockSha256 | Should -BeNullOrEmpty

        { New-AzdDeploymentReceipt -Template example -TemplateVersion 0.4.0 -Mode plan -EvidenceClass resourceMutation -EvidenceBinding $script:evidenceBinding `
                -LastSuccessfulDeploymentAt ([datetimeoffset]::Parse('2026-11-14T23:58:00Z')) -PayloadReadbackVerified -ComponentLockStatus verified -ComponentLockSha256 ('b' * 64) } | Should -Throw '*enforce mode*'
        { New-AzdDeploymentReceipt -Template example -TemplateVersion 0.4.0 -Mode enforce -Failed 1 -EvidenceClass resourceMutation -EvidenceBinding $script:evidenceBinding `
                -LastSuccessfulDeploymentAt ([datetimeoffset]::Parse('2026-11-14T23:58:00Z')) -PayloadReadbackVerified -ComponentLockStatus verified -ComponentLockSha256 ('b' * 64) } | Should -Throw '*reports failures*'
        { New-AzdDeploymentReceipt -Template example -TemplateVersion 0.4.0 -Mode enforce -Applied 1 -Artifacts 'reports/payload-readback.json' `
                -EvidenceClass resourceMutation -EvidenceBinding $script:evidenceBinding -LastSuccessfulDeploymentAt ([datetimeoffset]::Parse('2026-11-14T23:58:00Z')) `
                -PayloadReadbackVerified -ComponentLockStatus notApplicable -ComponentLockSha256 ('b' * 64) `
                -PayloadReadbackArtifact 'reports/payload-readback.json' -PayloadReadbackSha256 ('c' * 64) } | Should -Throw '*only when ComponentLockStatus is verified*'
        { New-AzdDeploymentReceipt -Template example -TemplateVersion 0.4.0 -Mode enforce -Applied 1 -EvidenceClass resourceMutation -EvidenceBinding $script:evidenceBinding `
                -LastSuccessfulDeploymentAt ([datetimeoffset]::Parse('2026-11-14T23:58:00Z')) -PayloadReadbackVerified -ComponentLockStatus unknown } | Should -Throw '*PayloadReadbackArtifact and PayloadReadbackSha256 are required*'
        { New-AzdDeploymentReceipt -Template example -TemplateVersion 0.4.0 -Mode enforce -Applied 1 -EvidenceClass resourceMutation -EvidenceBinding $script:evidenceBinding `
                -PayloadReadbackVerified -ComponentLockStatus unknown -PayloadReadbackArtifact 'reports/payload-readback.json' -PayloadReadbackSha256 ('c' * 64) } | Should -Throw '*LastSuccessfulDeploymentAt is required*'
    }

    It 'rejects a provenance argument supplied without explicit payload verification' {
        { New-AzdDeploymentReceipt -Template example -TemplateVersion 0.4.0 -Mode enforce -PayloadReadbackArtifact 'reports/payload-readback.json' } |
            Should -Throw '*require PayloadReadbackVerified*'
    }

    It 'preserves payload-readback evidence on a <CaseName> output collision' -ForEach @(
        @{ CaseName = 'same-path'; TargetPath = 'reports/payload-readback.json'; SkipOnPlatform = $false }
        @{ CaseName = 'Windows case alias'; TargetPath = 'reports/PAYLOAD-READBACK.JSON'; SkipOnPlatform = -not $IsWindows }
    ) {
        if ($SkipOnPlatform) {
            Set-ItResult -Skipped -Because 'This case requires Windows path equality.'
            return
        }
        $root = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $root 'reports') -Force | Out-Null
        $artifact = 'reports/payload-readback.json'
        $artifactPath = Join-Path $root $artifact
        $evidenceBytes = [System.Text.Encoding]::UTF8.GetBytes('{"evidence":"synthetic"}')
        [System.IO.File]::WriteAllBytes($artifactPath, $evidenceBytes)
        $receipt = New-AzdDeploymentReceipt -Template example -TemplateVersion 0.4.0 -Mode enforce -Applied 1 `
            -Artifacts $artifact -EvidenceClass resourceMutation -EvidenceBinding $script:evidenceBinding `
            -LastSuccessfulDeploymentAt ([datetimeoffset]::UtcNow.AddMinutes(-1)) -PayloadReadbackVerified -ComponentLockStatus unknown `
            -PayloadReadbackArtifact $artifact -PayloadReadbackSha256 (Get-FileHash -LiteralPath $artifactPath).Hash

        { Write-AzdDeploymentReceipt -Receipt $receipt -RepositoryRoot $root -OutputPath $TargetPath -SchemaPath $script:schemaPath } |
            Should -Throw '*cannot overwrite the payload-readback artifact*'
        [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($artifactPath)) |
            Should -BeExactly ([Convert]::ToBase64String($evidenceBytes))
        @(Get-ChildItem -LiteralPath (Join-Path $root 'reports') -Force).Count | Should -Be 1
    }

    It 'rejects a linked payload-readback path before replacing its evidence' {
        $root = Join-Path $TestDrive 'readback-link-root'
        $reports = Join-Path $root 'reports'
        New-Item -ItemType Directory -Path $reports -Force | Out-Null
        $evidencePath = Join-Path $reports 'payload-readback.json'
        Set-Content -LiteralPath $evidencePath -Value 'synthetic evidence' -NoNewline
        $linkType = if ($IsWindows) { 'Junction' } else { 'SymbolicLink' }
        New-Item -ItemType $linkType -Path (Join-Path $root 'alias') -Target $reports | Out-Null
        $artifact = 'alias/payload-readback.json'
        $originalHash = (Get-FileHash -LiteralPath $evidencePath).Hash
        $receipt = New-AzdDeploymentReceipt -Template example -TemplateVersion 0.4.0 -Mode enforce -Applied 1 `
            -Artifacts $artifact -EvidenceClass resourceMutation -EvidenceBinding $script:evidenceBinding `
            -LastSuccessfulDeploymentAt ([datetimeoffset]::UtcNow.AddMinutes(-1)) -PayloadReadbackVerified -ComponentLockStatus unknown `
            -PayloadReadbackArtifact $artifact -PayloadReadbackSha256 $originalHash

        { Write-AzdDeploymentReceipt -Receipt $receipt -RepositoryRoot $root -OutputPath 'reports/payload-readback.json' -SchemaPath $script:schemaPath } |
            Should -Throw '*Payload-readback artifact cannot traverse*'
        (Get-FileHash -LiteralPath $evidencePath).Hash | Should -BeExactly $originalHash
    }

    It 'keeps an existing destination and its payload-readback evidence byte-for-byte' {
        $root = Join-Path $TestDrive 'existing-provenance-output'
        New-Item -ItemType Directory -Path (Join-Path $root 'reports') -Force | Out-Null
        $artifact = 'reports/payload-readback.json'
        $artifactPath = Join-Path $root $artifact
        $output = 'reports/provenance.json'
        $outputPath = Join-Path $root $output
        [System.IO.File]::WriteAllBytes($artifactPath, [byte[]] @(0x01, 0xAA, 0x00))
        $receipt = New-AzdDeploymentReceipt -Template example -TemplateVersion 0.4.0 -Mode enforce -Applied 1 `
            -Artifacts $artifact -EvidenceClass resourceMutation -EvidenceBinding $script:evidenceBinding `
            -LastSuccessfulDeploymentAt ([datetimeoffset]::UtcNow.AddMinutes(-1)) -PayloadReadbackVerified -ComponentLockStatus unknown `
            -PayloadReadbackArtifact $artifact -PayloadReadbackSha256 (Get-FileHash -LiteralPath $artifactPath).Hash

        Write-AzdDeploymentReceipt -Receipt $receipt -RepositoryRoot $root -OutputPath $output -SchemaPath $script:schemaPath |
            Should -BeExactly $output
        $originalReceipt = [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($outputPath))
        $receipt.summary.applied = 2
        { Write-AzdDeploymentReceipt -Receipt $receipt -RepositoryRoot $root -OutputPath $output -SchemaPath $script:schemaPath } |
            Should -Throw
        [Convert]::ToBase64String([System.IO.File]::ReadAllBytes($outputPath)) | Should -BeExactly $originalReceipt
        [System.IO.File]::ReadAllBytes($artifactPath) | Should -Be @(0x01, 0xAA, 0x00)
        @(Get-ChildItem -LiteralPath (Join-Path $root 'reports') -Force).Count | Should -Be 2
    }

    It 'continues replacing existing schema <Version> receipts' -ForEach @(
        @{ Version = '1.0'; Bound = $false }
        @{ Version = '1.1'; Bound = $true }
    ) {
        $receiptArgs = @{ Template = 'example'; TemplateVersion = '0.4.0'; Mode = 'enforce'; Applied = 1 }
        if ($Bound) {
            $receiptArgs.EvidenceClass = 'resourceMutation'
            $receiptArgs.EvidenceBinding = $script:evidenceBinding
        }
        $receipt = New-AzdDeploymentReceipt @receiptArgs
        $receipt.schemaVersion | Should -BeExactly $Version
        $output = "reports/legacy-$Version.json"
        Write-AzdDeploymentReceipt -Receipt $receipt -RepositoryRoot $TestDrive -OutputPath $output -SchemaPath $script:schemaPath |
            Should -BeExactly $output
        $receipt.summary.applied = 2
        Write-AzdDeploymentReceipt -Receipt $receipt -RepositoryRoot $TestDrive -OutputPath $output -SchemaPath $script:schemaPath |
            Should -BeExactly $output
        $written = Get-Content -LiteralPath (Join-Path $TestDrive $output) -Raw | ConvertFrom-Json
        $written.summary.applied | Should -Be 2
    }

    It 'rejects partial, mismatched, and unregistered management evidence' {
        { New-AzdDeploymentReceipt -Template example -TemplateVersion 0.2.0 -Mode enforce -EvidenceClass resourceMutation } | Should -Throw '*both required*'
        $wrongKind = $script:evidenceBinding | ConvertTo-Json -Depth 10 | ConvertFrom-Json -AsHashtable
        $wrongKind.operation = @{ id = '22222222-2222-2222-2222-222222222222'; kind = 'cleanup' }
        { New-AzdDeploymentReceipt -Template example -TemplateVersion 0.2.0 -Mode enforce -EvidenceClass resourceMutation -EvidenceBinding $wrongKind } | Should -Throw '*does not match*'
        { New-AzdDeploymentReceipt -Template example -TemplateVersion 0.2.0 -Mode enforce -EvidenceClass resourceMutation -EvidenceBinding $script:evidenceBinding `
                -ManagementNextActions @(@{ code = 'openUrl'; owner = 'operator'; priority = 'required' }) } | Should -Throw '*not registered*'
    }

    It 'rejects obvious sensitive data and unsafe artifact paths before writing' {
        { New-AzdDeploymentReceipt -Template example -TemplateVersion 0.1.0 -Mode enforce -Details @{ clientSecret = 'do-not-write' } } | Should -Throw '*sensitive*'
        { New-AzdDeploymentReceipt -Template example -TemplateVersion 0.1.0 -Mode enforce -OperationalActions 'Bearer do-not-write' } | Should -Throw '*cannot be written*'
        { New-AzdDeploymentReceipt -Template example -TemplateVersion 0.1.0 -Mode enforce -Artifacts '../outside.json' } | Should -Throw '*repository-relative*'
    }

    It 'revalidates direct receipt objects before writing' {
        $receipt = New-AzdDeploymentReceipt -Template example -TemplateVersion 0.1.0 -Mode enforce
        $receipt.template = ''
        { Write-AzdDeploymentReceipt -Receipt $receipt -RepositoryRoot $TestDrive -SchemaPath $script:schemaPath } | Should -Throw '*Template must be nonempty*'

        $receipt = New-AzdDeploymentReceipt -Template example -TemplateVersion 0.1.0 -Mode enforce
        $receipt.artifacts = @('reports/output.json?sig=secret')
        { Write-AzdDeploymentReceipt -Receipt $receipt -RepositoryRoot $TestDrive -SchemaPath $script:schemaPath } | Should -Throw '*cannot be written*'

        $receipt = New-AzdDeploymentReceipt -Template example -TemplateVersion 0.1.0 -Mode enforce
        $receipt.artifacts = @((1..501 | ForEach-Object { "reports/$_.json" }))
        { Write-AzdDeploymentReceipt -Receipt $receipt -RepositoryRoot $TestDrive -SchemaPath $script:schemaPath } | Should -Throw '*limited to 500*'
        $receipt.artifacts = @()
        $receipt.operationalActions = @((1..501 | ForEach-Object { "Action $_" }))
        { Write-AzdDeploymentReceipt -Receipt $receipt -RepositoryRoot $TestDrive -SchemaPath $script:schemaPath } | Should -Throw '*limited to 500*'
    }

    It 'rejects ambiguous output paths before creating directories or moving the receipt' {
        $receipt = New-AzdDeploymentReceipt -Template example -TemplateVersion 0.1.0 -Mode enforce
        $root = Join-Path $TestDrive 'ambiguous-output-root'
        New-Item -ItemType Directory -Path $root | Out-Null
        foreach ($outputPath in @('', '.', 'reports/', 'reports//receipt.json', 'reports/./receipt.json', 'reports/receipt.json:metadata', 'reports\receipt.json')) {
            { Write-AzdDeploymentReceipt -Receipt $receipt -RepositoryRoot $root -OutputPath $outputPath -SchemaPath $script:schemaPath } | Should -Throw
        }
        Test-Path -LiteralPath (Join-Path $root 'reports') | Should -BeFalse
    }

    It 'rejects an existing directory as the receipt target' {
        $root = Join-Path $TestDrive 'directory-target-root'
        $reports = Join-Path $root 'reports'
        New-Item -ItemType Directory -Path $reports -Force | Out-Null
        $receipt = New-AzdDeploymentReceipt -Template example -TemplateVersion 0.1.0 -Mode enforce

        { Write-AzdDeploymentReceipt -Receipt $receipt -RepositoryRoot $root -OutputPath 'reports' -SchemaPath $script:schemaPath } | Should -Throw '*must name a file*'
        @(Get-ChildItem -LiteralPath $reports -Force).Count | Should -Be 0
    }

    It 'includes the emitted newline in the receipt byte limit' {
        $receipt = New-AzdDeploymentReceipt -Template example -TemplateVersion 0.1.0 -Mode enforce
        $payloadBytes = [System.Text.Encoding]::UTF8.GetByteCount(($receipt | ConvertTo-Json -Depth 30) + "`n")
        $root = Join-Path $TestDrive 'byte-limit-root'
        New-Item -ItemType Directory -Path $root | Out-Null

        InModuleScope Azd.DeploymentReceipt {
            param($Receipt, $RepositoryRoot, $SchemaPath, $PayloadBytes)
            $originalLimit = $script:MaxReceiptBytes
            try {
                $script:MaxReceiptBytes = $PayloadBytes
                { Write-AzdDeploymentReceipt -Receipt $Receipt -RepositoryRoot $RepositoryRoot -SchemaPath $SchemaPath } | Should -Not -Throw
                $script:MaxReceiptBytes = $PayloadBytes - 1
                { Write-AzdDeploymentReceipt -Receipt $Receipt -RepositoryRoot $RepositoryRoot -OutputPath 'reports/too-small.json' -SchemaPath $SchemaPath } | Should -Throw '*exceeds 1 MiB*'
            }
            finally {
                $script:MaxReceiptBytes = $originalLimit
            }
        } -Parameters @{ Receipt = $receipt; RepositoryRoot = $root; SchemaPath = $script:schemaPath; PayloadBytes = $payloadBytes }
    }

    It 'does not replace an existing receipt when the supplied receipt is invalid' {
        $reports = Join-Path $TestDrive 'reports'
        New-Item -ItemType Directory -Path $reports -Force | Out-Null
        $path = Join-Path $reports 'deployment-receipt.json'
        Set-Content -LiteralPath $path -Value 'preserve-me' -NoNewline

        $invalid = [pscustomobject]@{
            schemaVersion = '1.0'
            template = 'example'
            templateVersion = '0.1.0'
            mode = 'plan'
            summary = @{ applied = 1 }
            artifacts = @()
            operationalActions = @()
            details = @{}
        }
        { Write-AzdDeploymentReceipt -Receipt $invalid -RepositoryRoot $TestDrive -SchemaPath $script:schemaPath } | Should -Throw '*cannot report applied*'
        Get-Content -LiteralPath $path -Raw | Should -Be 'preserve-me'
    }

    It 'rejects a report directory that traverses a reparse point' {
        $root = Join-Path $TestDrive 'root'
        $outside = Join-Path $TestDrive 'outside'
        New-Item -ItemType Directory -Path $root, $outside | Out-Null
        $link = Join-Path $root 'reports'
        if ([System.Runtime.InteropServices.RuntimeInformation]::IsOSPlatform([System.Runtime.InteropServices.OSPlatform]::Windows)) {
            New-Item -ItemType Junction -Path $link -Target $outside | Out-Null
        }
        else {
            New-Item -ItemType SymbolicLink -Path $link -Target $outside | Out-Null
        }
        $receipt = New-AzdDeploymentReceipt -Template example -TemplateVersion 0.1.0 -Mode enforce

        { Write-AzdDeploymentReceipt -Receipt $receipt -RepositoryRoot $root -SchemaPath $script:schemaPath } | Should -Throw '*reparse point*'
        Test-Path -LiteralPath (Join-Path $outside 'deployment-receipt.json') | Should -BeFalse
    }
}
