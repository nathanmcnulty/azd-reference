# Portfolio updates

## Registry

`portfolio/consumers.json` records machine-neutral checkout directories,
solution roots, repository validation workflows, offline validation entry points,
approved component versions, rollout rings, and adoption state.
Callers supply the local portfolio root; the registry contains no absolute paths
or credentials.

`repositoryValidationWorkflow` and `validation.entryPoint` are relative to the
consumer repository checkout root. This keeps a monorepo solution explicit: for
example, PIM registers `.github/workflows/validate-azd-pim.yml` and
`azd-pim/scripts/Test-Repository.ps1`, while validation still runs with the
solution root as its working directory.

A component-free standalone solution registers an empty `components` array.
This keeps its validation and governance contract visible without claiming a
vendored component dependency that does not exist.

Use [`standards/standalone-promotion.md`](../standards/standalone-promotion.md)
when a registered consumer is moving out of `azd-work-in-progress`. Component
rollout automation updates an existing consumer; it does not replace the
standalone-repository promotion process.

When a consumer declares `desiredBaseline`, both planning and preparation pass
that exact value to component synchronization. Preparation writes it into
`azd-components.lock.json` in the same transaction as the component update and
reports the resulting baseline.

`Get-AzdPortfolioStatus.ps1` is read-only. It does not fetch, clone, checkout,
execute consumer code, or write reports by default. It validates locks and reports
unavailable checkouts, unsafe or missing files, substantive drift, unmanaged
canonical targets, release-tag provenance mismatches, version differences, and
repository baseline findings. Each consumer's declared validation workflow must
exist; the generic baseline does not assume a file named `validate.yml`.
Baseline checks include SHA-pinned external
actions, top-level `contents: read` workflow permissions, and grouped, bounded
Dependabot updates.

The separate `tooling/Get-AzdGitHubGovernanceStatus.ps1` audit queries live
repository settings without changing them. It checks the selected-action
policy, SHA enforcement, default workflow permissions, Dependabot security
updates, public-repository scanning controls, and the authoritative default
branch and release-tag rulesets. Run it with an authenticated `gh` session
that can read repository administration settings:

```powershell
./tooling/Get-AzdGitHubGovernanceStatus.ps1 `
  -Repository nathanmcnulty/azd-risk-based-ca `
  -AsJson
```

The audit deliberately treats exact required status-check names as live
repository configuration. A workflow file can exist while a ruleset still
requires an obsolete context, as happened when a matrix validation job was
renamed. The audit does not approve, merge, bypass, or alter settings.

## Release tags

A reviewed component release uses:

```text
component/<component-id>/v<semantic-version>
```

The tag's committed manifest ID and version must match the requested component.
The lock records the resolved full commit, and status checks both the tag label
and committed manifest before accepting that provenance. Repository rules should
block tag update and deletion while retaining an administrator recovery path.
Create and verify releases using the fail-closed
[component release procedure](component-releases.md). Portfolio adoption starts
only after the explicit `Test-AzdReleaseIntegrity.ps1 -AcceptComponentRelease`
gate verifies the exact signed tag, reviewed commit and supplied attested bundle,
in addition to maintainer review and immutable-tag governance preflight. A green
attestation workflow alone is insufficient. The automated Prepare and Publish
boundaries and the publication command require this gate. Standalone preparation
for source authoring remains available and does not establish release acceptance.

## Planning

Plan is the default and performs no consumer mutation:

```powershell
./tooling/Update-AzdPortfolio.ps1 `
  -Component notification-contracts `
  -Version 1.0.0 `
  -PortfolioRoot C:\GitHub
```

The requested version must match the registry and an exact reviewed tag. During
a staged rollout, consumers assigned another desired version are intentionally
skipped so pilot, early, and broad rings can advance independently.

## Preparing branches

Prepare requires a separate worktree root and a registered, repository-owned
PowerShell validation entry point:

```powershell
./tooling/Update-AzdPortfolio.ps1 `
  -Component notification-contracts `
  -Version 1.0.0 `
  -PortfolioRoot C:\GitHub `
  -Operation Prepare `
  -WorktreeRoot C:\GitHub\azd-component-update-worktrees
```

The updater creates a deterministic local branch from `origin/<defaultBranch>`,
synchronizes only managed component files and the lock, rejects all unrelated
changes, runs validation within the registry timeout, commits explicit paths,
rechecks lock bytes, managed hashes and allowed paths after validation, and
removes the temporary worktree after success. A no-op also removes its
temporary branch. A failure preserves the worktree for diagnosis and creates no
remote state.

On Windows, a successful preparation tolerates a short-lived directory handle
only when Git has already unregistered the exact worktree and the residual path
is an empty, non-reparse directory under the dedicated worktree root. Cleanup
uses bounded non-recursive retries; every other residue remains a hard failure.

If a reviewed component version intentionally stops managing a file, add
`-PruneRemovedFiles`. Pruning remains fail-closed: it requires a new component
version and refuses to delete a locally modified managed file.

## Publishing draft pull requests

Publishing is an explicitly confirmed operation layered on the same preparation
path. First acquire and verify the original release bundle using the
[component release procedure](component-releases.md), retaining the trusted
resolved revision and bundle path:

```powershell
./tooling/Publish-AzdPortfolioUpdates.ps1 `
  -Component notification-contracts `
  -Version 1.0.0 `
  -PortfolioRoot C:\GitHub `
  -WorktreeRoot C:\GitHub\azd-component-update-worktrees `
  -ExpectedRevision $accepted.revision `
  -ReleaseBundlePath $accepted.bundlePath
```

The publisher first verifies that the exact component tag exists on the
`azd-reference` origin and resolves to the same commit as the local tag. For each
consumer, it binds fetch and push operations to the registry's exact repository
URL, rejects Git URL rewrite configuration from every visible scope, refreshes
and verifies the live default branch immediately before isolated preparation,
and refuses to adopt an existing deterministic update branch. It then validates
and atomically creates the prepared branch with an expected-absent Git lease,
which cannot overwrite an existing ref, verifies
that the live remote head is the exact prepared commit, and opens
one draft pull request containing the source revision, prepared commit,
managed-file hashes, validation entry point, and rollback command. `-WhatIf`
stops before branch preparation or remote mutation and returns the intended
consumers and branch names. Real publication requires the supplied bundle and
same expected immutable revision; the revision is checked against the trusted
selected tag and the prepared lock. Acceptance runs before preparation and again
immediately before each branch write. The publisher reproduces the component
update in a disposable detached worktree and compares its entire Git tree with
the prepared commit, including unrelated lock entries and the registry-approved
baseline. It does not run consumer validation on the publication runner.

The publisher requires an authenticated GitHub CLI session. The create-only
`--force-with-lease=<ref>:` form is used solely to require that the remote ref
does not exist; it cannot overwrite or adopt an existing remote branch. The
publisher cannot perform an unconditional force-push,
approve, merge, or alter repository settings. A partial failure may leave a local
or remote update branch for diagnosis; inspect that exact branch and its draft PR
before retrying or cleaning it up.

If a portfolio-wide publication stops after earlier consumers have already
received draft pull requests, resume one remaining registered consumer at a
time without revisiting those remote branches. For the example below, set
`$approvedVersion` to the exact deployment-validation version approved for
`azd-pim` in the [registry](../portfolio/consumers.json). Check the
[runtime and duration requirements](../standards/deployment-validation.md#compatibility-checks)
before proposing a version change.

```powershell
./tooling/Publish-AzdPortfolioUpdates.ps1 `
  -Component deployment-validation `
  -Version $approvedVersion `
  -ConsumerId azd-pim `
  -PortfolioRoot C:\GitHub `
  -WorktreeRoot C:\GitHub\azd-component-update-worktrees `
  -WhatIf
```

Review the exact single-consumer plan, then rerun without `-WhatIf` and supply
`-ExpectedRevision` and `-ReleaseBundlePath` from the verified release. The
selector must identify exactly one registry entry that approves the requested
component version. Omitting `-ConsumerId` preserves the default all-consumer
publication behavior.

## Scheduled drift surveillance

`.github/workflows/portfolio-drift.yml` runs weekly and on manual dispatch. It
checks out fresh copies of the public registered consumers, runs the read-only
portfolio audit, fails on findings, and retains the JSON report for 30 days. The
workflow does not execute consumer validation scripts, authenticate to Azure or
Microsoft Graph, or mutate a consumer repository.

## Automated draft update pull requests

`.github/workflows/portfolio-updates.yml` reconciles the exact versions approved
in `portfolio/consumers.json`; it never discovers or selects a newer release on
its own. It runs after the weekly audit, on manual dispatch, and whenever the
registry changes on `main`. Existing exact update pull requests are skipped.

The workflow deliberately separates preparation from publication on different
fresh runners. It first
clones public consumers without persisted checkout credentials, audits their
current locks, acquires the unique successful release-attestation push run's
exact unexpired artifact, and verifies its signed tag and attested bundle before
updating or validating a consumer. It uses the same fixed commit with Git replace
objects disabled. The prepared Git bundle and original release bundle cross the
job boundary together through a one-day current-run workflow artifact. Consumer validation code and the App secret
never share a runner. Only after validation succeeds does the protected
`portfolio-updates` environment expose the GitHub App private key to a fresh
publication job. That job schema-validates and binds the prepared lock to the
trusted selected tag and verifies the original bundle with `github.token` before
minting an installation token. The minted installation token is limited to the one matrix repository and to `contents:
write` plus `pull_requests: write`; the publisher may only create the expected
branch and a draft pull request from the already validated commit.

Configure the reference repository with:

- environment: `portfolio-updates`, with a required reviewer when the repository
  plan supports deployment protection rules;
- repository or environment variable: `AZD_PORTFOLIO_APP_CLIENT_ID`;
- environment secret: `AZD_PORTFOLIO_APP_PRIVATE_KEY`.

Install the App only on registered consumer repositories. It does not need Azure
or Microsoft Graph permissions, Actions administration, repository
administration, issue access, or access to unregistered repositories. The weekly
read-only drift workflow remains independent of this publishing credential.

### Bounded manual runs

Manual dispatch requires `consumer`, the exact case-sensitive `id` from the
registry, and defaults `plan_only` to `true`. Wildcards, whitespace, unknown IDs,
and duplicate IDs are rejected. A selected consumer may have more than one
approved component update; the scope is one repository, not necessarily one PR.
Scheduled and registry-change runs continue to reconcile all registered consumers.

Plan-only clones and audits the selected public repository and checks for existing
exact update PRs with the workflow's read-only token. It uploads
`portfolio-update-plan.json` beside the status and readiness reports and explains
the selected scope in the job summary. It does not run consumer validation, prepare a branch,
request the publication environment, mint an App token, or publish. An empty
candidate list is a successful no-op, not evidence that App publication works.
The status report can contain `checkoutUnavailable` for unselected consumers;
those repositories are intentionally not cloned for a bounded run.

Before preparation and before App authentication, a side-effect-free guard checks
all candidate destination fields, the branch, component, and version against the
checked-out registry. It rejects a target outside the requested consumer. The
transferred branch and release bundles cannot redefine the candidate or expand
the App token's repository scope. Publication rechecks the guard and still uses the
existing prepared-branch validation and draft-only publisher.

Only Prepare proposes `actions: read` for cross-run artifact acquisition.
Publish's download is limited to the current run and needs no additional Actions
permission. No App grant changes or live workflow activation are part of this
source proposal. The publisher receives the existing workflow read credential
as `AZD_RELEASE_READ_TOKEN` and substitutes it for `GH_TOKEN` only inside a narrow
verification `try/finally`, restoring the App credential (or initial absence)
before writes. Local CLI calls can use existing `gh` authentication when that
separate read credential is absent. Credentials never appear in arguments or
reports.

For direct local CLI preparation, validation subprocesses omit
`AZD_RELEASE_READ_TOKEN`, `GH_TOKEN`, and `GITHUB_TOKEN`. This is defense in depth,
not an OS sandbox or a guarantee that a same-user child cannot access locally
saved authentication. Separate workflow runners provide the credential boundary.
Release artifacts have 90-day retention; missing or expired source artifacts
block automatic acquisition and therefore the workflow's publication path. Active protected-tag governance remains a separate maintainer check.

For a bounded proof:

1. Review and merge the workflow change separately, then choose one consumer with
   a genuine approved outstanding update, immutable release, clean managed files,
   and a registered validator. Do not manufacture drift or change desired versions
   merely to create a test target.
2. Dispatch with that exact consumer and `plan_only=true`. Review the plan and
   require exactly one candidate for the initial proof. If empty, select no
   substitute silently; report that no eligible update exists.
3. Before the proof publication dispatch, verify that the `portfolio-updates`
   environment actually has an effective required-reviewer gate. Naming the
   environment in YAML does not configure that protection. If the gate is absent
   or unavailable, stop and report the blocker; do not dispatch publication or
   change environment settings as part of this proof.
4. After approving the exact planned target, dispatch the same consumer with
   `plan_only=false`. Discovery runs again, so compare its current plan before
   allowing the protected publication environment. A changed candidate requires
   fresh review; the first plan is evidence, not a durable authorization token.
   Without a reviewer gate, this mode can publish every currently eligible
   component for the selected consumer before anyone can review the new plan.
5. Verify the App-authored draft PR, exact branch/files/locks, validator and hosted
   CI. Then rediscover read-only and confirm exact existing-PR suppression. Stop
   with the draft PR open; no merge or deployment is part of this proof.

Use only the existing App configuration. A missing installation or configuration
is a blocker to report, not permission to create credentials or expand grants.

### Readiness diagnostics

When the status audit produces a report, the discovery job writes readiness
to its Actions summary and retains `portfolio-update-readiness.json` in the
artifact, including when candidate selection fails. The report draws on the
existing status records, final candidate list, and optional selector
observations in `portfolio-update-selection.json`. It never
changes eligibility, retries publication, or searches for a replacement version.
Selection failure still fails the job; a missing plan or incomplete evidence is
unknown, not a successful empty plan. A completed selector receipt must match the
report's consumer scope and accompany the final plan.

For local use, record the selector observations with
`Get-AzdPortfolioUpdateCandidates.ps1 -ConsumerId azd-pim -ExcludeOpenPullRequests
-DiagnosticsPath ./selection.json`, retaining
its normal output as the final plan. Then project the same scope:

```powershell
./tooling/Get-AzdPortfolioUpdateReport.ps1 `
  -StatusPath ./portfolio-status.json `
  -CandidatesPath ./portfolio-update-plan.json `
  -SelectionDiagnosticsPath ./selection.json `
  -ConsumerId azd-pim `
  -SummaryPath ./readiness.md -AsJson
```

Each scoped record preserves the audit state and exact findings, with a next
action. `current` needs no version update; `versionAhead` requires registry-pin
review, never a downgrade. Missing/invalid desired or installed release tags name
the exact tag to verify, and lock source-revision mismatches remain blockers.
Absent adoption is explicit. Existing-PR suppression is claimed only after
successful selection with PR exclusion enabled and recorded exact head, base,
title, and PR URL evidence. Empty candidates alone do not establish suppression.
Unselected consumers' unavailable checkouts do not appear in the scoped report.

This report covers only registry declarations. Canonical source on `main`,
including a component not yet registered for a consumer, establishes neither a
release nor adoption. Local tag plus committed-manifest provenance is separate
from signed-release acceptance: the latter remains unverified until the existing
[component release procedure](component-releases.md) verifies the signed
annotated tag and exact attestation workflow. App installation/credential readiness
and the effective reviewer gate remain unknown; diagnostics read no secrets and
request no additional privileges. A plan-only run, current pin, or zero candidates
is not publication proof.
