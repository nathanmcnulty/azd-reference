Describe 'Maester hook portfolio targets' {
    It 'tracks the <ConsumerId> host contract at <Version>' -ForEach @(
        @{ ConsumerId = 'azd-maester-azureautomation'; Version = '1.1.0' }
        @{ ConsumerId = 'azd-maester-functionapp'; Version = '1.1.0' }
        @{ ConsumerId = 'azd-maester-containerappjob'; Version = '3.2.0' }
        @{ ConsumerId = 'azd-maester-azuredevops'; Version = '4.6.0' }
    ) {
        $registry = Get-Content -LiteralPath "$PSScriptRoot/../portfolio/consumers.json" -Raw | ConvertFrom-Json
        $consumer = @($registry.consumers | Where-Object id -CEQ $ConsumerId)
        $consumer.Count | Should -Be 1
        $hooks = @($consumer[0].components | Where-Object id -CEQ 'maester-azd-hooks')
        $hooks.Count | Should -Be 1
        $hooks[0].desiredVersion | Should -BeExactly $Version
    }
}

Describe 'Portfolio component status' {
    BeforeAll {
        $script:repoRoot = Split-Path $PSScriptRoot -Parent
    }

    BeforeEach {
        $caseRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        $reference = Join-Path $caseRoot 'reference'
        $portfolioRoot = Join-Path $caseRoot 'portfolio'
        New-Item -ItemType Directory -Path $reference, $portfolioRoot | Out-Null
        Copy-Item -LiteralPath (Join-Path $script:repoRoot 'components') -Destination $reference -Recurse
        Copy-Item -LiteralPath (Join-Path $script:repoRoot 'schemas') -Destination $reference -Recurse
        Copy-Item -LiteralPath (Join-Path $script:repoRoot 'tooling') -Destination $reference -Recurse
        Copy-Item -LiteralPath (Join-Path $script:repoRoot 'portfolio') -Destination $reference -Recurse
        & git -C $reference init --initial-branch main | Out-Null
        & git -C $reference config core.autocrlf false
        foreach ($setting in @('commit.gpgsign', 'tag.gpgsign')) {
            & git -C $reference config --local $setting false
            if ($LASTEXITCODE -ne 0) { throw "Unable to disable $setting in the Git reference fixture." }
        }
        & git -C $reference config user.name 'reference tests'
        & git -C $reference config user.email 'reference-tests@example.invalid'
        & git -C $reference add --all
        & git -C $reference commit -m 'Reference fixture' | Out-Null
        $currentManifest = Get-Content -LiteralPath (Join-Path $reference 'components/powershell/deployment-validation/component.json') -Raw | ConvertFrom-Json
        $currentVersion = [string] $currentManifest.version
        $versionParts = [version] $currentVersion
        $nextVersion = '{0}.{1}.0' -f $versionParts.Major, ($versionParts.Minor + 1)
        & git -C $reference tag "component/deployment-validation/v$currentVersion"
        $releaseRevision = (& git -C $reference rev-parse HEAD).Trim()
        $statusTool = Join-Path $reference 'tooling/Get-AzdPortfolioStatus.ps1'

        $checkout = Join-Path $portfolioRoot 'consumer-one'
        $managedRelative = 'scripts/vendor/Azd.DeploymentValidation/Azd.DeploymentValidation.psd1'
        $managed = Join-Path $checkout $managedRelative
        New-Item -ItemType Directory -Path (Split-Path -Parent $managed) -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $script:repoRoot 'components/powershell/deployment-validation/Azd.DeploymentValidation.psd1') -Destination $managed
        Set-Content -LiteralPath (Join-Path $checkout '.gitattributes') -Encoding utf8NoBOM -Value 'scripts/vendor/** text eol=lf'
        $workflowRoot = Join-Path $checkout '.github/workflows'
        New-Item -ItemType Directory -Path $workflowRoot -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $workflowRoot 'validate-consumer.yml') -Encoding utf8NoBOM -Value "name: Validate`non: push`npermissions:`n  contents: read`njobs: {}"
        $hash = (Get-FileHash -LiteralPath $managed -Algorithm SHA256).Hash.ToLowerInvariant()

        [ordered]@{
            manifestVersion = '1.0'
            components = @(
                [ordered]@{
                    id = 'deployment-validation'
                    version = $currentVersion
                    sourceRepository = 'https://github.com/nathanmcnulty/azd-reference'
                    sourceRevision = $releaseRevision
                    files = @(
                        [ordered]@{
                            source = 'components/powershell/deployment-validation/Azd.DeploymentValidation.psd1'
                            target = $managedRelative
                            sha256 = $hash
                        }
                    )
                }
            )
        } | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath (Join-Path $checkout 'azd-components.lock.json') -Encoding utf8NoBOM

        & git -C $checkout init --initial-branch main | Out-Null
        & git -C $checkout config core.autocrlf false
        foreach ($setting in @('commit.gpgsign', 'tag.gpgsign')) {
            & git -C $checkout config --local $setting false
            if ($LASTEXITCODE -ne 0) { throw "Unable to disable $setting in the Git consumer fixture." }
        }
        & git -C $checkout config user.name 'portfolio tests'
        & git -C $checkout config user.email 'portfolio-tests@example.invalid'
        & git -C $checkout remote add origin 'https://github.com/example/consumer-one.git'
        & git -C $checkout add --all
        & git -C $checkout commit -m 'Consumer fixture' | Out-Null

        $registryPath = Join-Path $portfolioRoot 'consumers.json'
        $registry = [ordered]@{
            schemaVersion = '1.0'
            referenceRepository = 'https://github.com/nathanmcnulty/azd-reference'
            consumers = @(
                [ordered]@{
                    id = 'consumer-one'
                    repository = 'https://github.com/example/consumer-one'
                    checkoutDirectory = 'consumer-one'
                    solutionRoot = '.'
                    defaultBranch = 'main'
                    repositoryValidationWorkflow = '.github/workflows/validate-consumer.yml'
                    rolloutRing = 'pilot'
                    adoption = 'adopted'
                    components = @(
                        [ordered]@{
                            id = 'deployment-validation'
                            desiredVersion = $currentVersion
                        }
                    )
                }
            )
        }
        $registry | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $registryPath -Encoding utf8NoBOM
    }

    It 'reports installed-only locks and desired versions with missing, lightweight and unsigned tags' {
        git -C $reference update-ref refs/remotes/origin/main $releaseRevision
        $registry.consumers[0].components[0].desiredVersion = $nextVersion
        $registry | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $registryPath
        $result = & $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath -ComponentReleaseReadiness
        $result.acceptance | Should -BeExactly 'notChecked'
        $installed = $result.components | Where-Object version -eq $currentVersion
        $installed.tag.state | Should -BeExactly 'lightweight'
        $installed.state | Should -BeExactly 'sourceOnly'
        $installed.installedSources[0].state | Should -BeExactly 'onMain'
        $installed.installedSources[0].payloadFindings.Count | Should -Be 0
        $desired = $result.components | Where-Object version -eq $nextVersion
        $desired.tag.state | Should -BeExactly 'missing'
        $desired.state | Should -BeExactly 'unknown'
        git -C $reference tag --force --annotate "component/deployment-validation/v$currentVersion" -m 'Unsigned fixture' | Out-Null
        ((& $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath -ComponentReleaseReadiness).components |
            Where-Object version -eq $currentVersion).tag.state | Should -BeExactly 'unsigned'
    }

    It 'checks a single consumer payload and distinguishes local non-main and unavailable pins' {
        git -C $reference update-ref refs/remotes/origin/main $releaseRevision
        $lockPath = Join-Path $checkout 'azd-components.lock.json'
        $lock = Get-Content -LiteralPath $lockPath -Raw | ConvertFrom-Json
        $lock.components[0].files[0].sha256 = '0' * 64
        git -C $reference commit --allow-empty -m 'Local-only fixture source' | Out-Null
        $lock.components[0].sourceRevision = (git -C $reference rev-parse HEAD).Trim()
        $lock | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $lockPath
        $result = & $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath -ComponentReleaseReadiness
        $result.components[0].installedSources[0].state | Should -BeExactly 'offMain'
        ($result.components[0].installedSources[0].payloadFindings -join ' ') | Should -Match 'sourcePayloadDiffersFromLock:'
        $lock.components[0].sourceRevision = '1' * 40
        $lock | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $lockPath
        $result = & $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath -ComponentReleaseReadiness
        $result.components[0].installedSources[0].state | Should -BeExactly 'unavailableLocally'
        $result.components[0].installedSources[0].payloadFindings | Should -Contain 'sourcePayloadNotChecked'
    }

    It 'retains desired versions and fails findings when available locks cannot be trusted' {
        $other = $registry.consumers[0] | ConvertTo-Json -Depth 10 | ConvertFrom-Json
        $other.id = 'consumer-two'
        $other.checkoutDirectory = 'missing'
        $registry.consumers += $other
        $registry | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $registryPath
        Set-Content -LiteralPath (Join-Path $checkout 'azd-components.lock.json') -Value '{}'
        $result = & $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath -ComponentReleaseReadiness
        $result.unavailableConsumers.reason | Should -Contain 'checkoutUnavailable'
        $result.unavailableConsumers.reason | Should -Contain 'invalidLock'
        $result.components[0].desiredBy.Count | Should -Be 2
        { & $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath -ComponentReleaseReadiness -FailOnFindings } |
            Should -Throw '*unresolved findings*'
    }

    It 'reports conflicting hashes for the same version and source path across consumers' {
        $other = $registry.consumers[0] | ConvertTo-Json -Depth 10 | ConvertFrom-Json
        $other.id = 'consumer-two'
        $other.checkoutDirectory = 'consumer-two'
        $registry.consumers += $other
        $registry | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $registryPath
        $otherPath = Join-Path $portfolioRoot 'consumer-two'
        git clone --quiet $checkout $otherPath
        git -C $otherPath remote set-url origin $other.repository
        $lockPath = Join-Path $otherPath 'azd-components.lock.json'
        $lock = Get-Content -LiteralPath $lockPath -Raw | ConvertFrom-Json
        $lock.components[0].files[0].sha256 = '0' * 64
        $lock | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $lockPath
        $result = & $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath -ComponentReleaseReadiness
        $result.components[0].conflictingSourcePaths | Should -Contain $lock.components[0].files[0].source
        $result.components[0].findings | Should -Contain 'conflictingLockedPayloads'
    }

    It 'reports verified tag and source evidence without accepting a release' {
        $name = "component/deployment-validation/v$currentVersion"
        git -C $reference tag --force --annotate $name -m 'Fixture tag' | Out-Null
        $object = (git -C $reference rev-parse "refs/tags/$name").Trim()
        $global:ReadinessResponses = @{
            'repos/nathanmcnulty/azd-reference/git/ref/heads/main' = @{ object = @{ sha = $releaseRevision } }
            "repos/nathanmcnulty/azd-reference/git/ref/tags/$name" = @{
                ref = "refs/tags/$name"; object = @{ type = 'tag'; sha = $object }
            }
            "repos/nathanmcnulty/azd-reference/git/tags/$object" = @{
                sha = $object; tag = $name; object = @{ type = 'commit'; sha = $releaseRevision }
                verification = @{ verified = $true; reason = 'valid' }
            }
        }
        function global:gh {
            param([Parameter(ValueFromRemainingArguments)][string[]] $Arguments)
            if ($Arguments[0] -cne 'api' -or $Arguments[2] -cne 'GET' -or
                -not $global:ReadinessResponses.ContainsKey($Arguments[-1])) {
                throw 'Unexpected GitHub request in the offline readiness fixture.'
            }
            $global:LASTEXITCODE = 0
            'HTTP/2 200'
            ''
            $global:ReadinessResponses[$Arguments[-1]] | ConvertTo-Json -Depth 8
        }
        try {
            $result = & $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath -ComponentReleaseReadiness -CheckGitHub
            $result.acceptance | Should -BeExactly 'notChecked'
            $result.components[0].state | Should -BeExactly 'tagAndSourceVerified'
            $global:ReadinessResponses["repos/nathanmcnulty/azd-reference/git/tags/$object"].verification.verified = 'true'
            $result = & $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath -ComponentReleaseReadiness -CheckGitHub
            $result.components[0].state | Should -BeExactly 'sourceOnly'
        }
        finally {
            Remove-Item Function:\gh -ErrorAction SilentlyContinue
            Remove-Variable ReadinessResponses -Scope Global
        }
    }

    It 'reports a current consumer without changing its checkout' {
        $before = @(& git -C $checkout status --porcelain)
        $result = @(& $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath)
        $result.Count | Should -Be 1
        $result[0].state | Should -Be 'current'
        $result[0].installedVersion | Should -Be $currentVersion
        @(& git -C $checkout status --porcelain) | Should -Be $before
    }

    It 'reports a component-free consumer without requiring a component lock' {
        & git -C $checkout rm azd-components.lock.json | Out-Null
        & git -C $checkout commit -m 'Remove unused component lock' | Out-Null
        $data = Get-Content -LiteralPath $registryPath -Raw | ConvertFrom-Json
        $data.consumers[0].components = @()
        $data | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $registryPath -Encoding utf8NoBOM

        $result = @(& $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath)
        $result.Count | Should -Be 1
        $result[0].state | Should -Be 'current'
        $result[0].component | Should -BeNullOrEmpty
        $result[0].findings | Should -Not -Contain 'lockMissing'
    }

    It 'reports an outdated component' {
        $data = Get-Content -LiteralPath $registryPath -Raw | ConvertFrom-Json
        $data.consumers[0].components[0].desiredVersion = $nextVersion
        $data | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $registryPath -Encoding utf8NoBOM
        (@(& $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath))[0].state | Should -Be 'outdated'
    }

    It 'reports a missing consumer-declared repository validation workflow' {
        $data = Get-Content -LiteralPath $registryPath -Raw | ConvertFrom-Json
        $data.consumers[0].repositoryValidationWorkflow = '.github/workflows/validate-other.yml'
        $data | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $registryPath -Encoding utf8NoBOM

        $result = (@(& $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath))[0]
        $result.findings | Should -Contain 'repositoryValidationWorkflowMissing:.github/workflows/validate-other.yml'
    }

    It 'honors explicit LF policy for a CRLF working representation' {
        $text = [System.IO.File]::ReadAllText($managed).Replace("`r`n", "`n").Replace("`n", "`r`n")
        [System.IO.File]::WriteAllText($managed, $text, [System.Text.UTF8Encoding]::new($false))
        (@(& $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath))[0].state | Should -Be 'current'
    }

    It 'reports a missing managed file and fails when requested' {
        Remove-Item -LiteralPath $managed
        (@(& $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath))[0].state | Should -Be 'missing'
        { & $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath -FailOnFindings } | Should -Throw '*portfolio contains*'
    }

    It 'rejects duplicate component declarations' {
        $data = Get-Content -LiteralPath $registryPath -Raw | ConvertFrom-Json
        $data.consumers[0].components = @($data.consumers[0].components[0], $data.consumers[0].components[0])
        $data | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $registryPath -Encoding utf8NoBOM
        { & $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath } | Should -Throw '*duplicate component*'
    }

    It 'reports a lock that does not originate from the installed release tag' {
        $lockPath = Join-Path $checkout 'azd-components.lock.json'
        $data = Get-Content -LiteralPath $lockPath -Raw | ConvertFrom-Json
        $data.components[0].sourceRevision = '0123456789abcdef0123456789abcdef01234567'
        $data | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $lockPath -Encoding utf8NoBOM
        (@(& $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath))[0].state | Should -Be 'sourceRevisionMismatch'
    }

    It 'keeps a matching source-only pin out of release acceptance and update selection' {
        git -C $reference tag --delete "component/deployment-validation/v$currentVersion" | Out-Null
        $LASTEXITCODE | Should -Be 0
        git -C $reference update-ref refs/remotes/origin/main $releaseRevision
        $LASTEXITCODE | Should -Be 0

        $result = & $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath
        $result.installedVersion | Should -BeExactly $result.desiredVersion
        $result.state | Should -BeExactly 'installedReleaseTagMissing'
        $result.findings | Should -Contain "desiredReleaseTagMissing:deployment-validation@$currentVersion"
        $result.findings | Should -Contain "installedReleaseTagMissing:deployment-validation@$currentVersion"
        { & $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath -FailOnFindings } |
            Should -Throw '*portfolio contains*'

        $readiness = & $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath -ComponentReleaseReadiness
        $readiness.acceptance | Should -BeExactly 'notChecked'
        $readiness.components[0].state | Should -BeExactly 'sourceOnly'
        $readiness.components[0].tag.state | Should -BeExactly 'missing'

        & (Join-Path $reference 'tooling/Get-AzdPortfolioUpdateCandidates.ps1') -PortfolioRoot $portfolioRoot `
            -RegistryPath $registryPath -ConsumerId 'consumer-one' -AsJson | Should -BeExactly '[]'
        {
            & (Join-Path $reference 'tooling/Update-AzdPortfolio.ps1') -PortfolioRoot $portfolioRoot `
                -RegistryPath $registryPath -ConsumerId 'consumer-one' -Component 'deployment-validation' `
                -Version $currentVersion -Operation Plan
        } | Should -Throw '*Reviewed component tag does not exist*'
    }

    It 'still reports an outdated version when its installed release tag is unavailable' {
        $lockPath = Join-Path $checkout 'azd-components.lock.json'
        $data = Get-Content -LiteralPath $lockPath -Raw | ConvertFrom-Json
        $data.components[0].version = '0.3.2'
        $data | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $lockPath -Encoding utf8NoBOM
        $result = (@(& $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath))[0]
        $result.state | Should -Be 'outdated'
        $result.findings | Should -Contain 'installedReleaseTagMissing:deployment-validation@0.3.2'
    }

    It 'rejects a release tag whose committed manifest has another version' {
        & git -C $reference tag "component/deployment-validation/v$nextVersion"
        $lockPath = Join-Path $checkout 'azd-components.lock.json'
        $data = Get-Content -LiteralPath $lockPath -Raw | ConvertFrom-Json
        $data.components[0].version = $nextVersion
        $data.components[0].sourceRevision = $releaseRevision
        $data | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $lockPath -Encoding utf8NoBOM
        $registry = Get-Content -LiteralPath $registryPath -Raw | ConvertFrom-Json
        $registry.consumers[0].components[0].desiredVersion = $nextVersion
        $registry | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $registryPath -Encoding utf8NoBOM

        $result = (@(& $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath))[0]
        $result.state | Should -Be 'installedReleaseTagInvalid'
        $result.findings | Should -Contain "desiredReleaseTagInvalid:deployment-validation@$nextVersion"
    }

    It 'audits action pinning, workflow permissions, and bounded dependency updates' {
        $workflowRoot = Join-Path $checkout '.github/workflows'
        New-Item -ItemType Directory -Path $workflowRoot -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $workflowRoot 'validate.yml') -Encoding utf8NoBOM -Value "name: Validate`non: push`njobs:`n  test:`n    runs-on: ubuntu-latest`n    steps:`n      - uses: actions/checkout@v4"
        New-Item -ItemType Directory -Path (Join-Path $checkout '.github') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $checkout '.github/dependabot.yml') -Encoding utf8NoBOM -Value "version: 2`nupdates: []"

        $result = (@(& $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath))[0]
        @($result.findings | Where-Object { $_ -like 'workflowActionUnpinned:*' }).Count | Should -Be 1
        @($result.findings | Where-Object { $_ -like 'workflowPermissionsNotRestricted:*' }).Count | Should -Be 1
        $result.findings | Should -Contain 'dependencyUpdatesNotGroupedAndBounded'
    }

    It 'accepts no default grants while still detecting unrestricted workflows' {
        $workflowRoot = Join-Path $checkout '.github/workflows'
        New-Item -ItemType Directory -Path $workflowRoot -Force | Out-Null
        @'
name: Attest release
on: push
permissions: {} # All job permissions must be explicit.
jobs:
  release:
    permissions:
      contents: read
      id-token: write
      attestations: write
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1
'@ | Set-Content -LiteralPath (Join-Path $workflowRoot 'attest.yml') -Encoding utf8NoBOM
        "name: Broad grants`non: push`npermissions: write-all`njobs: {}" |
            Set-Content -LiteralPath (Join-Path $workflowRoot 'broad.yml') -Encoding utf8NoBOM
        "name: No workflow grant`non: push`njobs:`n  test:`n    permissions: {}" |
            Set-Content -LiteralPath (Join-Path $workflowRoot 'job-only.yml') -Encoding utf8NoBOM

        $result = (@(& $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath))[0]
        $result.findings | Should -Not -Contain 'workflowPermissionsNotRestricted:.github/workflows/attest.yml'
        $result.findings | Should -Contain 'workflowPermissionsNotRestricted:.github/workflows/broad.yml'
        $result.findings | Should -Contain 'workflowPermissionsNotRestricted:.github/workflows/job-only.yml'
    }

    It 'requires every Dependabot update stream to be grouped and bounded' {
        New-Item -ItemType Directory -Path (Join-Path $checkout '.github') -Force | Out-Null
        $dependabot = @'
version: 2
updates:
  - package-ecosystem: github-actions
    directory: /
    open-pull-requests-limit: 5
    groups:
      actions:
        patterns: ['*']
  - package-ecosystem: npm
    directory: /
    schedule:
      interval: weekly
'@
        Set-Content -LiteralPath (Join-Path $checkout '.github/dependabot.yml') -Encoding utf8NoBOM -Value $dependabot
        $result = (@(& $statusTool -PortfolioRoot $portfolioRoot -RegistryPath $registryPath))[0]
        $result.findings | Should -Contain 'dependencyUpdatesNotGroupedAndBounded'
    }

    It 'keeps an unavailable checkout and later real drift visible in the workflow report' {
        $workflow = Get-Content -LiteralPath (Join-Path $script:repoRoot '.github/workflows/portfolio-drift.yml') -Raw
        $stepNames = @('Check out registered public consumers', 'Audit locks, provenance, drift, and repository baseline')
        $stepBodies = @{}
        foreach ($step in $stepNames) {
            $pattern = "(?s)- name: $([regex]::Escape($step))\r?\n.*?run: \|\r?\n(?<code>.*?)(?=\r?\n      - name:|\z)"
            $body = [regex]::Match($workflow, $pattern).Groups['code'].Value
            $body | Should -Not -BeNullOrEmpty
            $stepBodies[$step] = $body -replace '(?m)^          ', ''
        }
        $workflow | Should -Match ([regex]::Escape('if: ${{ !cancelled() && hashFiles(''portfolio-status.json'') != '''' }}'))
        ([regex]::Matches($workflow, 'Get-AzdPortfolioStatus\.ps1')).Count | Should -Be 1

        # Commit a complete baseline fixture, then deliberately drift one of its managed files.
        New-Item -Path (Join-Path $checkout '.azd') -ItemType Directory | Out-Null
        Set-Content -LiteralPath (Join-Path $checkout 'scripts/Test-Repository.ps1') -Value 'param()'
        foreach ($path in 'LICENSE', 'README.md', 'SECURITY.md', 'azure.yaml', '.azd/catalog.json') {
            Set-Content -LiteralPath (Join-Path $checkout $path) -Value 'fixture'
        }
        @'
version: 2
updates:
  - package-ecosystem: github-actions
    directory: /
    open-pull-requests-limit: 2
    groups:
      actions:
        patterns: ['*']
'@ | Set-Content -LiteralPath (Join-Path $checkout '.github/dependabot.yml')
        & git -C $checkout add --all
        & git -C $checkout commit -m 'Complete baseline' | Out-Null
        $LASTEXITCODE | Should -Be 0
        & git -C $checkout branch clean
        Add-Content -LiteralPath $managed -Value '# managed bytes changed'
        & git -C $checkout add --all
        & git -C $checkout commit -m 'Introduce managed-file drift' | Out-Null
        $LASTEXITCODE | Should -Be 0

        $jobRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path (Join-Path $jobRoot 'portfolio') -Force | Out-Null
        $jobReference = Join-Path $jobRoot 'portfolio/azd-reference'
        Move-Item -LiteralPath $reference -Destination $jobReference
        $prototype = (Get-Content -LiteralPath $registryPath -Raw | ConvertFrom-Json).consumers[0]
        $cases = [ordered]@{ 'consumer-unavailable' = 'main'; 'consumer-drifted' = 'main'; 'consumer-clean' = 'clean' }
        $consumers = @(foreach ($id in $cases.Keys) {
            $entry = $prototype | ConvertTo-Json -Depth 20 | ConvertFrom-Json
            $entry.id = $id
            $entry.repository = "https://github.com/example/$id"
            $entry.checkoutDirectory = $id
            $entry.defaultBranch = $cases[$id]
            $entry | Add-Member -NotePropertyName validation -NotePropertyValue @{ entryPoint = 'scripts/Test-Repository.ps1'; timeoutMinutes = 1 }
            $entry
        })
        @{
            schemaVersion = '1.0'
            referenceRepository = 'https://github.com/nathanmcnulty/azd-reference'
            consumers = $consumers
        } | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath (Join-Path $jobReference 'portfolio/consumers.json')

        $fixtureUrl = [uri]::new((Get-Item -LiteralPath $checkout).FullName, [UriKind]::Absolute).AbsoluteUri
        $missingUrl = [uri]::new((Join-Path $jobRoot 'missing.git'), [UriKind]::Absolute).AbsoluteUri
        $gitConfig = [ordered]@{
            'protocol.allow' = 'never'
            'protocol.file.allow' = 'always'
            "url.$missingUrl.insteadOf" = 'https://github.com/example/consumer-unavailable'
            "url.$fixtureUrl.insteadOf" = 'https://github.com/example/consumer-drifted'
            "url.$fixtureUrl/.insteadOf" = 'https://github.com/example/consumer-clean'
        }
        $overrides = @{ GIT_TERMINAL_PROMPT = '0'; GIT_CONFIG_COUNT = [string] $gitConfig.Count }
        $index = 0
        foreach ($key in $gitConfig.Keys) {
            $overrides["GIT_CONFIG_KEY_$index"] = $key
            $overrides["GIT_CONFIG_VALUE_$index"] = $gitConfig[$key]
            $index++
        }
        $saved = @{}
        $checkoutStep = Join-Path $jobRoot 'checkouts.ps1'
        Set-Content -LiteralPath $checkoutStep -Value @('$ErrorActionPreference = ''Stop''', $stepBodies[$stepNames[0]])
        Push-Location -LiteralPath $jobRoot
        try {
            try {
                foreach ($name in $overrides.Keys) {
                    $saved[$name] = [Environment]::GetEnvironmentVariable($name)
                    [Environment]::SetEnvironmentVariable($name, $overrides[$name])
                }
                $processPath = (Get-Process -Id $PID).Path
                # The workflow step uses exit, so run it in a separate process.
                $cloneLog = & $processPath -NoLogo -NoProfile -NonInteractive -File $checkoutStep 2>&1
                $LASTEXITCODE | Should -Be 0 -Because ($cloneLog -join [Environment]::NewLine)
                ($cloneLog -join [Environment]::NewLine) | Should -Match 'Unable to clone ''consumer-unavailable'''
                Test-Path -LiteralPath ./portfolio/consumer-drifted | Should -BeTrue -Because ($cloneLog -join [Environment]::NewLine)
            }
            finally {
                foreach ($name in $saved.Keys) { [Environment]::SetEnvironmentVariable($name, $saved[$name]) }
            }

            Test-Path -LiteralPath ./portfolio/consumer-unavailable | Should -BeFalse
            @(Get-ChildItem ./portfolio -Force -Filter '.drift-checkout-*').Count | Should -Be 0
            $reportStep = Join-Path $jobRoot 'report.ps1'
            Set-Content -LiteralPath $reportStep -Value @('$ErrorActionPreference = ''Stop''', $stepBodies[$stepNames[1]])
            $reportLog = & $processPath -NoLogo -NoProfile -NonInteractive -File $reportStep 2>&1
            $LASTEXITCODE | Should -Be 1
            ($reportLog -join [Environment]::NewLine) | Should -Match 'portfolio contains'
            $report = @(Get-Content -LiteralPath ./portfolio-status.json -Raw | ConvertFrom-Json)
            $report.Count | Should -Be 3
            ($report | Where-Object consumer -eq 'consumer-unavailable').state | Should -Be 'checkoutUnavailable'
            ($report | Where-Object consumer -eq 'consumer-drifted').state | Should -Be 'drifted'
            $healthy = $report | Where-Object consumer -eq 'consumer-clean'
            $healthy.state | Should -Be 'current'
            @($healthy.findings).Count | Should -Be 0 -Because "healthy findings: $($healthy.findings -join ', ')"
            # With only a healthy checkout in scope, the same workflow audit passes.
            $jobRegistry = Join-Path $jobReference 'portfolio/consumers.json'
            $onlyHealthy = Get-Content -LiteralPath $jobRegistry -Raw | ConvertFrom-Json
            $onlyHealthy.consumers = @($onlyHealthy.consumers | Where-Object id -eq 'consumer-clean')
            $onlyHealthy | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $jobRegistry
            $reportLog = & $processPath -NoLogo -NoProfile -NonInteractive -File $reportStep 2>&1
            $LASTEXITCODE | Should -Be 0 -Because ($reportLog -join [Environment]::NewLine)
            @(Get-Content -LiteralPath ./portfolio-status.json -Raw | ConvertFrom-Json).Count | Should -Be 1

            # A valid but empty registry must not make a missing report upload eligible.
            $onlyHealthy.consumers = @()
            $onlyHealthy | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $jobRegistry
            Remove-Item -LiteralPath ./portfolio-status.json
            $reportLog = & $processPath -NoLogo -NoProfile -NonInteractive -File $reportStep 2>&1
            $LASTEXITCODE | Should -Be 1
            ($reportLog -join [Environment]::NewLine) | Should -Match 'did not produce a JSON report'
            Test-Path -LiteralPath ./portfolio-status.json | Should -BeFalse
        }
        finally {
            Pop-Location
        }
    }

}
