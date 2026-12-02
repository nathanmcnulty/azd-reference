# Portfolio repository health

Run this from `azd-reference` with PowerShell 7.6 or later and a Git version
that supports `--no-lazy-fetch`. Use the directory containing the trusted
portfolio clones as `$root`.

```powershell
./tooling/Get-AzdRepositoryHealth.ps1 -PortfolioRoot $root -AsJson
./tooling/Get-AzdRepositoryHealth.ps1 -PortfolioRoot $root -ReadLiveRefs -AsJson
```

The report uses the 22 GitHub governance entries plus the Website and Work in
Progress workspace repositories. It gives one row per workspace repository,
including missing checkouts. It requires the expected checkout root and origin
before attributing local evidence. Dirty status includes staged, unstaged and
untracked changes at that root, plus submodule commit changes. Inspect any
submodule worktree or additional linked worktree separately. The report skips
status when Git has executable clean filters configured.

Ahead and behind counts compare checked-out `HEAD` with the cached
`refs/remotes/origin/<expected-branch>`. The counts can describe a review
branch, as shown by the separate `branch` field. Missing refs and unequal tips
in shallow history leave counts unknown. Optional `gh api` GET reads look up
the registry's expected branch directly on GitHub. A mismatch shows that the
cached tip differs from GitHub at read time. A missing or failed read leaves
freshness unknown. Use repository metadata or the governance auditor to detect
an actual default-branch rename. The report queries each repository separately.

## Shared minimums and coverage

- For the 22 governed repositories, the local tool checks for regular files
  in the observed HEAD tree using the repository portion of the
  [baseline](../standards/repository-baseline.md). For registered consumers
  it also checks their declared validation workflow path. A present path
  establishes presence only. The license choice, security-policy contents,
  workflow behavior and required-check delivery need their own evidence.
- Use [Get-AzdPortfolioStatus.ps1](../tooling/Get-AzdPortfolioStatus.ps1) for
  the 11 component consumers' working-tree checks. It covers solution files,
  validation entry points, full-SHA action references, workflow-level read
  permissions and grouped/bounded Dependabot streams. Its workflow checks are
  lexical and dirty files can affect the results. Run it from clean trusted
  checkouts with `GIT_OPTIONAL_LOCKS=0` in the process environment.
- Use [Get-AzdGitHubGovernanceStatus.ps1](../tooling/Get-AzdGitHubGovernanceStatus.ps1)
  with the approved read session in the [audit runbook](github-governance-audit.md).
  It reads live action policy, token defaults, security controls and rulesets,
  including the exact required contexts. Retain unavailable reads and
  `manual-required` recovery verification as gaps in evidence. Read the actual
  Actions run or check conclusion for CI execution evidence.

The [governance standard](../standards/github-governance.md) allows narrow
job-scoped write permissions, CodeQL default setup where appropriate, private
plan limits and repository-specific status contexts and tag namespaces
(including `component/**/*` for Reference). Catalog metadata is recommended
under the local baseline and has separate enrollment in live governance.
Repository-specific validation filenames and deployment shapes belong to
each repository. Website is a publication app and Work in Progress hosts
multiple staged solutions. Use the existing
`azd-work-in-progress/scripts/Test-AzdPortfolioSecurity.ps1` with
`-Repository azd-website,azd-work-in-progress` for those two repositories.
Its public-security checks can be deferred for private repositories and its
classic protection check accepts configurations outside Reference's stricter
ruleset contract. Investigate inaccessible reads before calling them drift.

## Safe refresh sequence

1. Capture the local report, then request live refs. Inspect the branch and
   origin. Set aside dirty, detached, review-branch, missing or mismatched
   checkouts for owner review. Preserve the branch and any local changes.
2. When a ref refresh is authorized, fetch per repository after confirming
   its origin. Use `git -C <checkout> fetch --no-tags origin` to update cached
   tracking refs while leaving the current branch and files in place. If the
   live branch was renamed or history was rewritten, review the new tip and
   ancestry before proceeding.
3. Rerun the report. If explicitly authorized to update a clean default
   branch that is behind only, use `git -C <checkout> merge --ff-only
   refs/remotes/origin/<default>` while on that branch. Pause if the
   fast-forward fails or there are local commits to preserve.
4. Re-run the baseline and governance checks with fresh evidence. Verify
   successful CI at the exact revision before proposing a change to required
   checks. If GitHub reports a billing or spending-limit startup refusal,
   record the job annotation separately from test failures. Use local
   validation meanwhile and leave billing resolution to the account owner.

## Priorities from the 2026-12-02 read

The 24 workspace checkouts all resolved to their expected origins. Nineteen
were behind cached refs, including Device Notifications on a review branch
with one commit on each side. Auth Notifications and Maester Azure
Automation were dirty. GitHub returned all 24 branch tips. Cloud PC
Recommendations, Defender Reporting and MyWorkID matched their caches
locally, but those caches differed from GitHub.

1. Preserve the two dirty worktrees and the Device Notifications review
   branch. Refresh the three mismatched caches first, then review the
   behind-only default branches. This improves evidence for every other
   proposed fix.
2. Recheck the local file findings on refreshed source. Seven governed HEADs
   lacked one or both of `LICENSE` and `.gitattributes`. Prioritize the six
   missing license paths for owner review of the actual license and filename,
   then the three missing attribute files. All declared consumer workflow
   paths were present. Review component lock baseline metadata for the four
   Maester host consumers and Santa against exact release tags in Reference.
3. Reconcile governance and CI findings against exact branch tips, current
   check producers and plan coverage before staging repo-specific PRs.
   The live Reference auditor reported 19 current repositories and three
   visibility mismatches. Auth Notifications also lacked the registry's
   `Analyze (actions)` and `dependency-review` contexts in its live ruleset.
   Confirm intended visibility and check availability with the owner before
   proposing any registry or ruleset changes. Website and Work in Progress
   recorded 20 passes and two private public-security deferrals under the
   WIP audit policy.

On 2026-12-02, GitHub annotated two hosted jobs as unable to start because
of failed account payments or a spending limit.
[Auth Notifications PR #36, job 143353767713](https://github.com/nathanmcnulty/azd-auth-notifications/actions/runs/46848601861/job/143353767713)
and [Website PR #115, job 143353842874](https://github.com/nathanmcnulty/azd-website/actions/runs/46848710110/job/143353842874).

The latest scheduled Reference governance run started, then failed at token
minting with an empty client ID. It produced no governance report. Review
availability of the existing audit App variable in that workflow context
with the owner before relying on scheduled output.
[Reference governance run](https://github.com/nathanmcnulty/azd-reference/actions/runs/46439734829)

Santa's Linux validation for PR #318 reached offline artifact tests and
timed out in the resume namespace fixture. Triage that failure on its own PR.
The successful Windows job and the Linux test output establish that this
run started on hosted runners.
[Santa validation run](https://github.com/nathanmcnulty/azd-santa/actions/runs/46848730914)
