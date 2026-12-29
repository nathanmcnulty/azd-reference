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

function Invoke-PublisherGh {
    param([string] $Step, [string[]] $Arguments, [string] $Hint)
    # Treat failures explicitly, without forwarding API responses or partial JSON.
    $PSNativeCommandUseErrorActionPreference = $false
    $output = @(& gh @Arguments 2>&1)
    $code = $LASTEXITCODE
    if ($code -ne 0) {
        $details = $output -join "`n"
        $reason = switch -Regex ($details) {
            'unknown (command|flag)|unrecognized option' { $upgrade; break }
            'rate limit' { 'GitHub API rate limit reached. Retry after the reset.'; break }
            'HTTP 401|not logged in|gh auth login|bad credentials' { $authHint; break }
            'HTTP 403' { 'GitHub denied access (HTTP 403). Check the active account and permissions.'; break }
            'HTTP 404' { 'GitHub resource unavailable (HTTP 404). Check repository and workflow access.'; break }
            'could not resolve|no such host|error connecting|timeout' { 'Check WSL DNS and network access to api.github.com.'; break }
            default { $Hint }
        }
        throw "$Step failed ($ghVersion, exit $code). $reason"
    }
    $output | Where-Object { $_ -is [string] }
}

function Assert-TagAvailable {
    if (git tag --list $tag) { throw "Local tag exists. Inspect it before continuing: $tag" }
    if (git ls-remote --refs origin $ref) { throw "Published tag is immutable: $tag" }
}

Push-Location (Split-Path $PSScriptRoot)
try {
    $upgrade = 'Upgrade gh inside WSL using https://github.com/cli/cli/blob/trunk/docs/install_linux.md'
    $authHint = 'Check gh auth status --hostname github.com in WSL. If needed, run gh auth login --hostname github.com --web.'
    $ghVersion = 'GitHub CLI'
    $ghVersion = (Invoke-PublisherGh 'gh --version' @('--version') $upgrade | Select-Object -First 1)
    Write-Host "$ghVersion ($((Get-Command gh).Source))"
    $helpText = Invoke-PublisherGh 'gh attestation verify --help' @('attestation','verify','--help') $upgrade | Out-String
    foreach ($flag in '--source-ref','--source-digest','--signer-digest','--signer-workflow','--deny-self-hosted-runners','--cert-oidc-issuer','--predicate-type') {
        if (!$helpText.Contains($flag)) { throw "$ghVersion lacks gh attestation verify $flag. $upgrade" }
    }
    $account = Invoke-PublisherGh 'GitHub login (gh api user)' @('api','user','--jq','.login') $authHint
    if (!$account) { throw $authHint }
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
    $checks = Invoke-PublisherGh 'gh run list (validate.yml)' @(
        'run','list','-R',$repository,'--workflow','validate.yml','--commit',$Commit,'--event','push',
        '--branch','main','--limit','1','--json','headSha,conclusion,url'
    ) 'Check GitHub Actions read access and gh run list --help.' | ConvertFrom-Json
    if (!$checks -or $checks.headSha -cne $Commit -or $checks.conclusion -ne 'success') { throw 'Main validation has not passed.' }
    $policy = & "$PSScriptRoot/Get-AzdGitHubGovernanceStatus.ps1" -Repository $repository -ReleaseTagValidationOnly
    if ($policy.repository -cne $repository -or $policy.scope -cne 'releaseTags' -or
        $policy.pattern -cne 'refs/tags/component/**/*' -or $policy.state -cne 'current') {
        throw "Cannot verify immutable component tag rules for $repository. Check ruleset access and protections. $($policy.findings)"
    }
    $key = git config --default '' --path --get user.signingkey
    if (!$key -or (git config --default '' --get gpg.format) -cne 'ssh' -or ![IO.Path]::IsPathFullyQualified($key) -or !(Test-Path -LiteralPath $key -PathType Leaf)) {
        throw 'Configure gpg.format ssh and user.signingkey with an absolute private key path.'
    }
    $public = (Get-Content -LiteralPath "$key.pub" -Raw).Trim()
    if ($public -cnotmatch '^ssh-ed25519 ([A-Za-z0-9+/]+=*)( [^\r\n]*)?\z') { throw 'Expected one Ed25519 public key.' }
    $material = "ssh-ed25519 $($Matches[1])"
    $registered = @(Invoke-PublisherGh 'Public SSH signing keys' @('api',"users/$account/ssh_signing_keys",'--paginate','--jq','.[].key') $authHint)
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
        $run = Invoke-PublisherGh 'gh run list (release-attestation.yml)' @(
            'run','list','-R',$repository,'--workflow','release-attestation.yml','--commit',$Commit,'--event','push',
            '--branch',$tag,'--limit','1','--json','databaseId,headBranch,headSha,event,url'
        ) 'Check GitHub Actions read access and gh run list --help.' | ConvertFrom-Json
    }
    if (!$run -or $run.headSha -cne $Commit -or $run.headBranch -cne $tag -or $run.event -ne 'push') { throw 'Missing exact attestation run.' }
    Write-Host $run.url
    try { gh run watch $run.databaseId -R $repository --exit-status }
    catch { throw "Attestation watch failed. Check $($run.url) before resuming. Do not republish." }
    $name = 'azd-reference-' + $tag.Replace('/','-')
    $dir = [IO.Directory]::CreateTempSubdirectory('azd-bundle-').FullName
    Invoke-PublisherGh 'Attestation bundle download' @('run','download',$run.databaseId,'-R',$repository,'--name',$name,'--dir',$dir) "Check $($run.url). Do not republish."
    & "$PSScriptRoot/Test-AzdReleaseIntegrity.ps1" -AcceptComponentRelease -ExpectedRepository $repository -ExpectedTag $tag -ExpectedCommit $Commit -BundlePath "$dir/$name.tar.gz"
} finally { Pop-Location }
