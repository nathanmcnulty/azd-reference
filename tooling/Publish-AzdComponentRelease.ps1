#Requires -Version 7.4
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('(?-i)^[a-z][a-z0-9-]{1,62}[a-z0-9]\z')][string] $Component,
    [Parameter(Mandatory)][ValidatePattern('^(0|[1-9][0-9]*)(\.(0|[1-9][0-9]*)){2}\z')][string] $Version,
    [Parameter(Mandatory)][ValidatePattern('(?-i)^[0-9a-f]{40}\z')][string] $Commit,
    [switch] $Publish
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$repository = 'nathanmcnulty/azd-reference'
$tag = "component/$Component/v$Version"
$ref = "refs/tags/$tag"
if (!$IsLinux) { throw 'Use Linux or WSL with OpenSSH and Bash.' }
if ($env:GH_HOST -and $env:GH_HOST -ne 'github.com') { throw 'Expected github.com.' }

function Assert-TagAvailable {
    if (git tag --list $tag) { throw "Local tag exists. Inspect it before continuing: $tag" }
    if (git ls-remote --refs origin $ref) { throw "Published tag is immutable: $tag" }
}

Push-Location (Split-Path $PSScriptRoot)
try {
    $url = "https://github.com/$repository"
    foreach ($remote in @((git remote get-url origin), (git remote get-url --push --all origin))) {
        if ($remote -isnot [string] -or $remote -cnotin @($url, "$url.git")) { throw 'Expected one canonical HTTPS origin.' }
    }
    if (git status --porcelain) { throw 'Start from a clean Reference checkout.' }
    git fetch --no-tags origin refs/heads/main
    git --no-replace-objects merge-base --is-ancestor $Commit FETCH_HEAD
    Assert-TagAvailable
    $paths = @(git --no-replace-objects ls-tree -r --name-only $Commit -- components |
        Where-Object { $_ -cmatch '^components/(?:[^/]+/)+component\.json$' })
    $matching = @(foreach ($path in $paths) {
        $manifest = (git --no-replace-objects show "${Commit}:$path" | ConvertFrom-Json)
        if ($manifest.id -ceq $Component) {
            if ($manifest.version -cne $Version) { throw "Version mismatch in $path" }
            $path
        }
    })
    if ($matching.Count -ne 1) { throw 'Expected a single component manifest at the reviewed commit.' }
    $checks = gh run list -R $repository --workflow validate.yml --commit $Commit --event push --branch main --limit 1 --json headSha,conclusion,url | ConvertFrom-Json
    if (!$checks -or $checks.headSha -cne $Commit -or $checks.conclusion -ne 'success') { throw 'Main validation has not passed.' }
    # The governance helper handles individual API exit codes, including optional endpoints.
    $policy = & {
        $PSNativeCommandUseErrorActionPreference = $false
        & "$PSScriptRoot/Get-AzdGitHubGovernanceStatus.ps1" -Repository $repository
    }
    if ($policy.repository -cne $repository -or $policy.state -ne 'current') { throw "Check governance findings: $($policy.findings)" }
    $helpText = gh attestation verify --help | Out-String
    foreach ($flag in '--source-ref','--source-digest','--signer-digest','--signer-workflow','--deny-self-hosted-runners','--cert-oidc-issuer','--predicate-type') {
        if (!$helpText.Contains($flag)) { throw "Upgrade gh for $flag support." }
    }

    $key = git config --path --get user.signingkey
    if ((git config --get gpg.format) -cne 'ssh' -or ![IO.Path]::IsPathFullyQualified($key) -or !(Test-Path -LiteralPath $key -PathType Leaf)) {
        throw 'Configure gpg.format ssh and user.signingkey with an absolute private key path.'
    }
    $public = (Get-Content -LiteralPath "$key.pub" -Raw).Trim()
    if ($public -cnotmatch '^ssh-ed25519 ([A-Za-z0-9+/]+=*)( [^\r\n]*)?\z') { throw 'Expected one Ed25519 public key.' }
    $material = "ssh-ed25519 $($Matches[1])"
    $account = gh api user --jq .login
    $registered = @(gh api "users/$account/ssh_signing_keys" --paginate --jq '.[].key')
    if (!($registered | Where-Object { ($_ -split ' ',3)[1] -ceq ($material -split ' ')[1] })) { throw "Signing key missing on $account." }
    $identity = git var GIT_COMMITTER_IDENT
    Write-Host "$repository  $tag`n$Commit  $matching`n$($checks.url)`nGitHub $account  $identity"
    ssh-keygen -lf "$key.pub"
    if (!$Publish) { Write-Host 'Preflight passed. No tag created. Use -Publish after review.'; return }
    if ((Read-Host "Confirm the GitHub push account and verified email above. Type $tag to sign and publish") -cne $tag) {
        throw 'Cancelled before signing.'
    }
    Assert-TagAvailable
    $temp = (New-TemporaryFile).FullName
    try {
        Set-Content -LiteralPath $temp -Value "maintainer $material" -Encoding ascii
        # The private key is loaded only during tag creation. Read the passphrase from the terminal.
        ssh-agent bash -c 'set -e; ssh-add -t 60 "$1" </dev/tty; git -c user.signingkey="$1.pub" tag -s "$2" "$3" -m "$4"' -- $key $tag $Commit "$Component $Version"
        $object = git rev-parse --verify "$ref^{tag}"
        git -c "gpg.ssh.allowedSignersFile=$temp" verify-tag $object
        if ((git rev-parse "$object^{commit}") -cne $Commit) { throw 'Tag target mismatch.' }
        git push --no-follow-tags origin "${object}:$ref"
    } finally { Remove-Item -LiteralPath $temp }
    Write-Host "Published $ref ($object). Keep this tag immutable even if attestation fails."
    $run = $null
    for ($attempt = 0; $attempt -lt 12 -and !$run; $attempt++) {
        if ($attempt) { Start-Sleep 5 }
        $run = gh run list -R $repository --workflow release-attestation.yml --branch $tag --commit $Commit --event push --limit 1 --json databaseId,headBranch,headSha,event,url | ConvertFrom-Json
    }
    if (!$run -or $run.headSha -cne $Commit -or $run.headBranch -cne $tag -or $run.event -ne 'push') { throw 'Missing exact attestation run.' }
    Write-Host $run.url
    gh run watch $run.databaseId -R $repository --exit-status
    $name = 'azd-reference-' + $tag.Replace('/','-')
    $dir = [IO.Directory]::CreateTempSubdirectory('azd-bundle-').FullName
    gh run download $run.databaseId -R $repository --name $name --dir $dir
    & "$PSScriptRoot/Test-AzdReleaseIntegrity.ps1" -AcceptComponentRelease -ExpectedRepository $repository -ExpectedTag $tag -ExpectedCommit $Commit -BundlePath "$dir/$name.tar.gz"
} finally { Pop-Location }
