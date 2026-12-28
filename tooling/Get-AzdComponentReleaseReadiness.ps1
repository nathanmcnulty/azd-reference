# Called by Get-AzdPortfolioStatus.ps1 after registry validation.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string] $ReferenceRoot,
    [Parameter(Mandatory)][string] $PortfolioRoot,
    [Parameter(Mandatory)] $Registry,
    [switch] $CheckGitHub,
    [switch] $AsJson,
    [switch] $FailOnFindings
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$referenceRepository = 'https://github.com/nathanmcnulty/azd-reference'
$endpoint = 'repos/nathanmcnulty/azd-reference'
$localMain = & git -C $ReferenceRoot rev-parse --verify --quiet 'refs/remotes/origin/main^{commit}' 2>$null
$liveMain = $null
if ($CheckGitHub) {
    if ($Registry.referenceRepository -cne $referenceRepository -or
        ($env:GH_HOST -and $env:GH_HOST -cne 'github.com')) {
        throw 'GitHub readiness checks require the canonical Reference repository on github.com.'
    }
    Import-Module (Join-Path $PSScriptRoot 'Azd.GitHubGovernance.psm1')
    $main = Get-AzdGitHubApiResult "$endpoint/git/ref/heads/main"
    if ($main.successful -and $main.data.object.sha -cmatch '^[0-9a-f]{40}$') {
        $liveMain = $main.data.object.sha
    }
}

$sourceCache = @{}
$blobDigests = @{}
function Get-SourceDigest([string] $Revision, [string] $Path) {
    $blob = & git -C $ReferenceRoot rev-parse --verify --quiet --end-of-options "${Revision}:$Path" 2>$null
    if ($LASTEXITCODE -ne 0 -or $blob -cnotmatch '^[0-9a-f]{40}$') { return $null }
    if (-not $blobDigests.ContainsKey($blob)) {
        $start = [System.Diagnostics.ProcessStartInfo]::new('git')
        $start.WorkingDirectory = $ReferenceRoot
        $start.UseShellExecute = $false
        $start.RedirectStandardOutput = $true
        $start.RedirectStandardError = $true
        foreach ($argument in 'cat-file', 'blob', $blob) { $start.ArgumentList.Add($argument) }
        $process = [System.Diagnostics.Process]::Start($start)
        try {
            $discard = $process.StandardError.ReadToEndAsync()
            $hash = [System.Security.Cryptography.SHA256]::HashData($process.StandardOutput.BaseStream)
            $process.WaitForExit()
            $null = $discard.GetAwaiter().GetResult()
            $blobDigests[$blob] = if ($process.ExitCode -eq 0) { [Convert]::ToHexString($hash).ToLowerInvariant() }
            else { $null }
        }
        finally { $process.Dispose() }
    }
    $blobDigests[$blob]
}

function Get-SourceState([string] $Revision) {
    if ($sourceCache.ContainsKey($Revision)) { return $sourceCache[$Revision] }
    $state = 'unknown'
    $null = & git -C $ReferenceRoot cat-file -e "$Revision^{commit}" 2>$null
    $local = $LASTEXITCODE -eq 0
    if ($CheckGitHub -and $liveMain) {
        if ($Revision -ceq $liveMain) { $state = 'onMain' }
        else {
            $comparison = Get-AzdGitHubApiResult "$endpoint/compare/$Revision...${liveMain}?per_page=1"
            if ($comparison.successful) {
                $state = if ($comparison.data.merge_base_commit.sha -ceq $Revision) { 'onMain' } else { 'offMain' }
            }
            elseif ($comparison.statusCode -eq 404) {
                $commit = Get-AzdGitHubApiResult "$endpoint/git/commits/$Revision"
                if ($commit.statusCode -in 404, 422) { $state = 'unreachableOnGitHub' }
            }
        }
    }
    elseif (-not $CheckGitHub) {
        if (-not $local) { $state = 'unavailableLocally' }
        elseif ($localMain) {
            & git -C $ReferenceRoot merge-base --is-ancestor $Revision $localMain 2>$null
            if ($LASTEXITCODE -eq 0) { $state = 'onMain' }
            elseif ($LASTEXITCODE -eq 1 -and
                (& git -C $ReferenceRoot rev-parse --is-shallow-repository) -ceq 'false') { $state = 'offMain' }
        }
    }
    $sourceCache[$Revision] = [pscustomobject]@{ revision = $Revision; state = $state; availableLocally = $local }
    $sourceCache[$Revision]
}

function Get-TagEvidence([string] $Component, [string] $Version) {
    $name = "component/$Component/v$Version"
    $ref = "refs/tags/$name"
    $localObject = & git -C $ReferenceRoot rev-parse --verify --quiet --end-of-options $ref 2>$null
    $resolved = Resolve-ComponentReleaseRevision -ReferenceRoot $ReferenceRoot -ComponentId $Component -Version $Version
    $state = 'unknown'
    $revision = $resolved.revision
    if ($CheckGitHub) {
        $remote = Get-AzdGitHubApiResult "$endpoint/git/ref/tags/$name"
        if ($remote.statusCode -eq 404 -and $liveMain) { $state = 'missing' }
        elseif ($remote.successful -and $remote.data.ref -ceq $ref -and $remote.data.object.sha -cmatch '^[0-9a-f]{40}$') {
            $object = $remote.data.object
            if ($object.type -ceq 'commit') {
                $state = 'lightweight'
                $revision = $object.sha
            }
            elseif ($object.type -ceq 'tag') {
                $tag = Get-AzdGitHubApiResult "$endpoint/git/tags/$($object.sha)"
                if ($tag.successful -and $tag.data.sha -ceq $object.sha -and $tag.data.tag -ceq $name -and
                    $tag.data.object.type -ceq 'commit' -and $tag.data.object.sha -cmatch '^[0-9a-f]{40}$') {
                    $revision = $tag.data.object.sha
                    if ($tag.data.verification.reason -ceq 'unsigned') { $state = 'unsigned' }
                    elseif ($tag.data.verification.verified -is [bool] -and $tag.data.verification.verified) {
                        $state = 'signatureVerified'
                    }
                    else { $state = 'signatureUnverified' }
                }
            }
            else { $state = 'invalid' }
            if ($localObject -and $localObject -cne $object.sha) { $state = 'localTagMismatch' }
        }
    }
    elseif (-not $localObject) { $state = 'missing' }
    else {
        $kind = & git -C $ReferenceRoot cat-file -t $localObject 2>$null
        if ($kind -ceq 'commit') { $state = 'lightweight' }
        elseif ($kind -ceq 'tag') {
            $signature = @(& git -C $ReferenceRoot for-each-ref '--format=%(contents:signature)' $ref 2>$null)
            if ($LASTEXITCODE -eq 0) {
                $state = if (($signature -join '').Trim()) { 'signatureUnverified' } else { 'unsigned' }
            }
        }
        else { $state = 'invalid' }
    }
    [pscustomobject]@{
        name = $name
        state = $state
        revision = $revision
        manifest = if ($revision -and $revision -ceq $resolved.revision) { $resolved.state } else { 'unknown' }
        source = if ($revision) { Get-SourceState $revision } else { $null }
    }
}

$records = [System.Collections.Generic.List[object]]::new()
$unavailable = [System.Collections.Generic.List[object]]::new()
foreach ($consumer in $Registry.consumers) {
    foreach ($desired in $consumer.components) {
        $records.Add([pscustomobject]@{ consumer = $consumer.id; key = "$($desired.id)@$($desired.desiredVersion)"; installed = $null })
    }
    $root = Resolve-SafeDirectory -Root $PortfolioRoot -RelativePath $consumer.checkoutDirectory -Label 'Checkout directory'
    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        $unavailable.Add([pscustomobject]@{ consumer = $consumer.id; reason = 'checkoutUnavailable' })
        continue
    }
    $solution = Resolve-SafeDirectory -Root $root -RelativePath $consumer.solutionRoot -Label 'Solution root'
    if (-not (Test-Path -LiteralPath $solution -PathType Container)) {
        $unavailable.Add([pscustomobject]@{ consumer = $consumer.id; reason = 'solutionUnavailable' })
        continue
    }
    $lockPath = Resolve-SafeDirectory -Root $solution -RelativePath 'azd-components.lock.json' -Label 'Component lock'
    $problem = $null
    if ((Get-NormalizedOrigin -RepositoryRoot $root) -cne $consumer.repository) { $problem = 'originMismatch' }
    elseif (-not (Test-Path -LiteralPath $lockPath -PathType Leaf)) {
        if (@($consumer.components).Count) { $problem = 'lockMissing' }
    }
    else {
        try {
            $raw = Get-Content -LiteralPath $lockPath -Raw
            if (-not ($raw | Test-Json -SchemaFile (Join-Path $ReferenceRoot 'schemas/azd-components-lock.schema.json'))) {
                throw 'Invalid component lock.'
            }
            $lock = $raw | ConvertFrom-Json
            foreach ($installed in $lock.components) {
                $records.Add([pscustomobject]@{ consumer = $consumer.id; key = "$($installed.id)@$($installed.version)"; installed = $installed })
            }
        }
        catch { $problem = 'invalidLock' }
    }
    if ($problem) { $unavailable.Add([pscustomobject]@{ consumer = $consumer.id; reason = $problem }) }
}

$versions = @(
    foreach ($group in $records | Group-Object key | Sort-Object Name) {
        $component, $version = $group.Name -split '@', 2
        $installed = @($group.Group | Where-Object { $null -ne $_.installed })
        $tag = Get-TagEvidence $component $version
        $sources = @(
            foreach ($item in $installed) {
                $pin = $item.installed
                $source = if ($pin.sourceRepository -ceq $Registry.referenceRepository) { Get-SourceState $pin.sourceRevision }
                else { [pscustomobject]@{ revision = $pin.sourceRevision; state = 'differentRepository'; availableLocally = $null } }
                $payloadFindings = @(
                    if ($source.availableLocally) {
                        foreach ($file in $pin.files) {
                            $digest = Get-SourceDigest $source.revision $file.source
                            if (-not $digest) { "sourceBlobUnavailable:$($file.source)" }
                            elseif ($digest -cne $file.sha256) { "sourcePayloadDiffersFromLock:$($file.source)" }
                        }
                    }
                    elseif ($source.state -ne 'differentRepository') { 'sourcePayloadNotChecked' }
                )
                [pscustomobject]@{
                    consumer = $item.consumer; revision = $source.revision; state = $source.state
                    availableLocally = $source.availableLocally
                    payloadFindings = $payloadFindings
                }
            }
        )
        # Separate file subsets can be intentional. Flag contradictory digests only
        # for the same declared source path and repository.
        $conflicts = @(
            foreach ($repository in $installed | Group-Object { $_.installed.sourceRepository } -CaseSensitive) {
                foreach ($file in $repository.Group.installed.files | Group-Object source -CaseSensitive) {
                    if (@($file.Group.sha256 | Sort-Object -Unique).Count -gt 1) { $file.Name }
                }
            }
        ) | Sort-Object -CaseSensitive -Unique
        $findings = @(
            if ($tag.state -ne 'signatureVerified') { "tag:$($tag.state)" }
            if ($tag.manifest -ne 'valid') { "manifest:$($tag.manifest)" }
            if ($tag.source -and $tag.source.state -ne 'onMain') { "tagSource:$($tag.source.state)" }
            foreach ($source in $sources) {
                if ($source.state -ne 'onMain') { "$($source.consumer):$($source.state)" }
                foreach ($finding in $source.payloadFindings) { "$($source.consumer):$finding" }
                if ($tag.revision -and ($source.revision -cne $tag.revision -or $source.state -eq 'differentRepository')) {
                    "$($source.consumer):sourcePinDiffersFromTag"
                }
            }
            if (@($conflicts).Count -gt 0) { 'conflictingLockedPayloads' }
        )
        $state = if ($findings.Count -eq 0) { 'tagAndSourceVerified' }
        elseif (($tag.source -and ($tag.source.availableLocally -or $tag.source.state -in 'onMain', 'offMain')) -or
            @($sources | Where-Object { $_.availableLocally -or $_.state -in 'onMain', 'offMain' }).Count) { 'sourceOnly' }
        else { 'unknown' }
        [pscustomobject]@{
            component = $component; version = $version; state = $state; tag = $tag
            desiredBy = @($group.Group | Where-Object { $null -eq $_.installed } | ForEach-Object consumer | Sort-Object -Unique)
            installedSources = $sources; conflictingSourcePaths = @($conflicts); findings = $findings
        }
    }
)
$allVerified = $versions.Count -gt 0 -and $unavailable.Count -eq 0 -and
    @($versions | Where-Object state -ne 'tagAndSourceVerified').Count -eq 0
$result = [pscustomobject]@{
    basis = if ($CheckGitHub) { 'github' } else { 'localRefs' }
    mainRevision = if ($CheckGitHub) { $liveMain } else { $localMain }
    state = if ($allVerified) { 'tagAndSourceVerified' } else { 'findings' }
    acceptance = 'notChecked'
    unavailableConsumers = @($unavailable)
    components = $versions
}
if ($AsJson) { $result | ConvertTo-Json -Depth 10 } else { $result }
if ($FailOnFindings -and -not $allVerified) {
    throw 'Component release readiness has unresolved findings.'
}
