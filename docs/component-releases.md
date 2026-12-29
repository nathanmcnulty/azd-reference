# Component release tags

Component releases are immutable, signed annotated Git tags. A version is ready
for portfolio consumption only after the exact signed tag, reviewed commit and
supplied source bundle pass `Test-AzdReleaseIntegrity.ps1 -AcceptComponentRelease`.
A successful `Attest component release bundle` workflow alone is insufficient.
Source-only pilots, reviewed commits and passing tests are not component releases.

The tag name is:

```text
component/<component-id>/v<semantic-version>
```

An annotated but unsigned tag is not a release. Never move, replace, or delete a
published component tag to repair signing or attestation. Correct the cause,
prepare a new semantic patch version, and publish a new tag.

## Maintainer preflight

Use the existing portfolio registry and local consumer checkouts to review
release inputs before selecting tags:

```powershell
./tooling/Get-AzdPortfolioStatus.ps1 -PortfolioRoot .. -ComponentReleaseReadiness -AsJson
./tooling/Get-AzdPortfolioStatus.ps1 -PortfolioRoot .. -ComponentReleaseReadiness -CheckGitHub -AsJson
```

The offline view uses local tags and the cached `origin/main`. A missing local
object says nothing about public reachability. `-CheckGitHub` reads Reference's
live tag objects and main ancestry with `gh` and uses local objects for manifest
and payload checks. Refresh the checkout separately if evidence is stale or
missing. The report itself does not fetch Git objects or modify refs.

The report lists installed and desired versions independently, including
installed-only entries, and identifies missing or malformed locks and
unavailable checkouts. It distinguishes lightweight, unsigned and
unverified tags, shows source ancestry and pin differences, and compares
locked digests with available pinned blobs. Different locks for the same
component version conflict when they assign different digests to the same
source path in the same repository. Different commit SHAs and disjoint
file subsets alone do not establish a conflict. Use
`Test-AzdComponentDrift.ps1` to verify installed filesystem targets.

`unknown` means source evidence is unavailable. `sourceOnly` means a source
is identifiable and release findings remain. `tagAndSourceVerified` means the
exact tag signature, manifest, main ancestry and included pins passed the
readiness checks. `-FailOnFindings` also fails for missing or invalid consumer
inputs. Every report says `acceptance: notChecked`. Use the existing
`Test-AzdReleaseIntegrity.ps1 -AcceptComponentRelease` gate with the actual
bundle to establish release acceptance.

Start from a clean checkout of the reviewed merge on the default branch. Replace
the example values before running any command:

```powershell
$repository = 'nathanmcnulty/azd-reference'
$component = 'deployment-validation'
$version = '<new reviewed semantic version>'
$releaseCommit = '<full merged commit SHA>'
$tag = "component/$component/v$version"
$manifestPath = "components/powershell/$component/component.json"

git fetch origin main --tags
if ($LASTEXITCODE -ne 0) { throw 'Failed to refresh origin/main and tags.' }
git merge-base --is-ancestor $releaseCommit origin/main
if ($LASTEXITCODE -ne 0) { throw 'Release commit is not on origin/main.' }

$remoteTag = git ls-remote --tags origin "refs/tags/$tag"
if ($LASTEXITCODE -ne 0) { throw 'Failed to query remote tags.' }
if ($remoteTag) { throw "Tag already exists on origin: $tag" }
git show-ref --verify --quiet "refs/tags/$tag"
if ($LASTEXITCODE -eq 0) { throw "Tag already exists locally: $tag" }
if ($LASTEXITCODE -ne 1) { throw 'Failed to query local tags.' }

$manifest = (git show "${releaseCommit}:$manifestPath") | ConvertFrom-Json
if ($manifest.id -ne $component -or $manifest.version -ne $version) {
  throw 'Component manifest does not match the proposed tag.'
}

$governance = ./tooling/Get-AzdGitHubGovernanceStatus.ps1 `
  -Repository $repository `
  -ReleaseTagValidationOnly `
  -AsJson | ConvertFrom-Json
$tagFindings = @($governance.findings | Where-Object { $_ -match '^releaseTag' })
if ($governance.state -ne 'current' -or $governance.pattern -cne 'refs/tags/component/**/*' -or $tagFindings.Count -gt 0) {
  throw "Active immutable release-tag rules were not verified: $tagFindings"
}
```

Use the component's actual manifest path when it is not under
`components/powershell`. Review the component diff, changelog, lifecycle status,
and repository validation for the exact merge. Confirm that no later default-
branch change must be part of the release.

The maintainer must have a Git signing key configured locally and recognizable by
GitHub for the same account that will push the tag. GPG and SSH public keys must
be registered with that account; S/MIME must chain to a root GitHub trusts.
Confirm the key, signing format, committer identity, and GitHub verification setup
before creating the tag:

```powershell
git config --get user.signingkey
git config --get gpg.format
git var GIT_COMMITTER_IDENT
```

An empty signing key is a stop condition. Git supports GPG, SSH, and S/MIME tag
signatures; use the repository maintainer's established format and GitHub's
current [signature-verification guidance](https://docs.github.com/authentication/managing-commit-signature-verification/about-commit-signature-verification).
Do not generate or register a new key as an incidental part of a release.

## Create and verify locally

Create the tag only after the preflight succeeds:

```powershell
git tag -s $tag $releaseCommit -m "$component $version"
if ($LASTEXITCODE -ne 0) { throw "Failed to create signed tag: $tag" }
git verify-tag $tag
if ($LASTEXITCODE -ne 0) { throw "Local signature verification failed: $tag" }

$resolvedCommit = git rev-list -n 1 $tag
if ($LASTEXITCODE -ne 0 -or $resolvedCommit -notmatch '^[0-9a-f]{40}$') {
  throw 'Failed to resolve the local tag to one full commit SHA.'
}
if ($resolvedCommit -ne $releaseCommit) {
  throw "Tag resolves to $resolvedCommit instead of $releaseCommit."
}
```

If local verification fails, delete only the unpublished local tag, repair the
signing configuration, and repeat the preflight. Do not push an unverifiable tag.

## Push and verify on GitHub

Push one exact tag, without a force option:

```powershell
git push origin "refs/tags/$tag:refs/tags/$tag"
if ($LASTEXITCODE -ne 0) { throw "Tag push failed: $tag" }
```

The push alone does not establish release acceptance. The shared gate below
checks that the GitHub reference is the same annotated tag object as the local
tag; its internal name and commit are exact, and GitHub's signature verification
is Boolean `true`. The producer also binds that verified commit to the local
tag, checkout and event SHA before archiving the verified identity.

If GitHub does not verify a published tag, leave it immutable. Diagnose the
signing identity and use a new patch version after review.

## Confirm attestation

The tag push starts `.github/workflows/release-attestation.yml`. Wait for that
exact push run to finish successfully. Acquire only the uniquely matching,
unexpired artifact, then verify the original bundle:

```powershell
$bundlePath = Join-Path $env:TEMP "azd-reference-$($tag.Replace('/', '-')).tar.gz"
$bundle = ./tooling/Get-AzdComponentReleaseBundle.ps1 `
  -ExpectedRepository $repository `
  -ExpectedTag $tag `
  -ExpectedCommit $releaseCommit `
  -DestinationPath $bundlePath
$accepted = ./tooling/Test-AzdReleaseIntegrity.ps1 `
  -AcceptComponentRelease `
  -ExpectedRepository $repository `
  -ExpectedTag $tag `
  -ExpectedCommit $releaseCommit `
  -BundlePath $bundle.bundlePath
$accepted
```

The destination must be a new file in an existing directory. Acquisition binds
repository, workflow path, tag, commit, successful push run and exact artifact
ID. Missing, ambiguous, expired or malformed evidence fails closed. It does not
choose the newest run, create an archive locally, or treat acquisition as
acceptance. Release artifacts currently expire after 90 days. Expiration is an
explicit adoption blocker, not permission to rebuild or skip release evidence.

The gate reads the component manifest from the exact tagged commit and requires
its ID/version to match the validated tag. It verifies the supplied bundle with
`gh attestation verify` constrained to `nathanmcnulty/azd-reference`, that exact
source tag and full commit, `.github/workflows/release-attestation.yml` at that
same signer commit, SLSA provenance v1, the GitHub Actions OIDC issuer, and
`--deny-self-hosted-runners`. The host is explicitly `github.com`. It records the
bundle's SHA-256 and checks that the
bytes did not change during verification. Missing or expired artifacts,
unavailable/unsupported verification, malformed evidence, mismatched identities
and verification failures all stop acceptance; there is no workflow-success
fallback. Use a GitHub CLI version supporting these
[verification options](https://cli.github.com/manual/gh_attestation_verify).

Record the returned tag, `tagObject`, `revision`, `bundleSha256` and
`attestationVerified` alongside the workflow run URL. Only then prepare consumer
locks and their normal review and validation pull requests.

For multiple components at the same merge, complete this verification for the
first tag before pushing the next. Each tag has its own immutable identity,
workflow run, bundle, and attestation result.

## Reuse at publication and adoption boundaries

Run the same explicit gate after a publisher obtains the release bundle and
again before an adoption caller uses that release. Supply the already reviewed
repository/tag/full commit and an already available bundle; the verifier does
not discover or download releases. `-RepositoryRoot` may point to a local
reference checkout containing the expected tag and commit. Acceptance is
currently intentionally scoped to `nathanmcnulty/azd-reference` on `github.com`.

Use the returned immutable `revision` for subsequent `Sync-AzdComponent.ps1
-Revision` calls and lock provenance. Do not resolve `-Version` or the tag again
after acceptance: a later ref lookup would reopen a check/use gap. Keep the
reviewed expected commit fixed across publication and adoption. The result is a
single invocation's evidence, not a reusable authorization or a new receipt
format. Its `state: accepted` is explicitly scoped by `evidenceScope` to signed-
tag and attested-bundle identity, not acceptance of every release-policy rule.
Existing synchronization raw-blob hashes and drift checks still apply.

The portfolio workflow now requires acquisition and acceptance before consumer
validation, transfers the original release bundle with its prepared Git branch,
and re-verifies the bundle and prepared lock before creating an App token. The
publisher requires `-ReleaseBundlePath` and `-ExpectedRevision` for publication,
then repeats acceptance immediately before writing each consumer branch. It
reproduces the selected component update from the prepared commit's parent and
requires exact Git-tree equality before publication. Earlier acceptance output
is never sufficient authorization.

`Update-AzdPortfolio.ps1 -ExpectedRevision` uses that fixed commit for every
synchronization read, with Git replacement objects disabled. Standalone Plan and
source-authoring Prepare remain available without acceptance; they do not prove
a released adoption. Standalone adoption callers must verify the supplied bundle
first and pass the same accepted revision. The workflow proposes `actions: read`
only in Prepare to acquire the original cross-run artifact; Publish downloads
its current-run prepared artifact and does not add this permission or any App
grant. This source change does not activate a workflow, create a release, change
permissions live, or establish active immutable-tag ruleset protection. The
maintainer's governance, default-branch ancestry and change-review preflight
remain separate requirements. Source-only pilots remain unreleased until actual
release evidence passes.

Without `-AcceptComponentRelease`, the tool retains its offline static audit.
The existing `-Tag` option adds only local annotated-tag/signature checking; it
is not component-release acceptance. The explicit acceptance mode always throws
on failure and cannot be weakened with `-FailOnFindings` omitted.

## Interactive SSH publisher for Linux and WSL

Use PowerShell 7.4+, Git with SSH signing, OpenSSH, Bash, and a recent GitHub
CLI with all the attestation verification flags above. Use a clean, reviewed
Reference checkout with a single canonical HTTPS origin. Configure Git with
your verified email, name, `gpg.format ssh`, and an absolute `user.signingkey`
path to an encrypted Ed25519 private key with a matching adjacent `.pub` file.
Register the public key as a signing key on the GitHub account used for both
`gh` and HTTPS pushes. Review the component, lifecycle status and changelog
before proceeding. This helper handles stable version numbers only.

```powershell
$release = @{
    Component = 'notification-contracts'
    Version = '1.0.1'
    Commit = '<full reviewed merge SHA>'
}
./tooling/Publish-AzdComponentRelease.ps1 @release
```

The release check uses only the repository rulesets API. It requires an active
`refs/tags/component/**/*` ruleset with no exclusions and both update and
deletion blocked. Missing or unreadable protection stops publication. Run
`Get-AzdGitHubGovernanceStatus.ps1` separately without `-ReleaseTagValidationOnly`
for the full administrative audit.

The default checks the remote, ancestry, manifest, main validation, active immutable component tag rules,
tag availability, CLI capabilities and public signing key registration. It
fetches main and leaves the tag namespace alone. Verify the printed identity,
key fingerprint and commit. When ready, repeat with `-Publish` and type the
full requested tag at the prompt. A temporary SSH agent loads the key for
up to 60 seconds during signing. The helper verifies the signed object, pushes
only that object to its tag ref and follows the attestation workflow through
the shared acceptance gate. Keep the returned evidence and bundle.

If interrupted, check both local and remote refs first. If the tag reached
GitHub, resume at **Confirm attestation** above. Never replace a published tag.
