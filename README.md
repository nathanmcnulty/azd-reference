# azd-reference

Canonical standards, reusable components, and synchronization tooling for the
`nathanmcnulty/azd-*` solution portfolio.

This repository is an authoring source, not a deployment dependency. Every
published `azd` template must remain self-contained after `azd init`, even when
this repository is unavailable.

## Start a solution

Run `./tooling/New-AzdSolution.ps1 -Name azd-example -Destination ../azd-example`
from a clean reference checkout. The destination must be new. Use `-CliOnly`
to omit the GUI manifest. Review the sample infrastructure and permissions,
replace sample checks with real ones and add administrator instructions before
publishing. See [maintaining solutions](docs/solution-maintenance.md) and the
[optional Paseo skill](skills/azd-maintain/SKILL.md).

## Requirements and validation

Use 64-bit PowerShell 7.6 or later for authoring, tooling, and validation.
The test baseline is Pester 6.2 or later; CI selects Pester 6.2.0 explicitly.

Use Node.js 26 LTS for the catalog validator build and local tests, including
the SWA viewer and cost pilot. Run `nvm install` and `nvm use` from this root
or put the latest 26.x LTS patch on `PATH`. Windows and Ubuntu CI read the
same `.nvmrc` before running Pester and npm. See the [catalog maintainer
guide](docs/catalog-validation-operations.md#build-and-test-the-validator)
for the packaged Action runtime.

```powershell
Install-Module Pester -MinimumVersion 6.2.0 -Scope CurrentUser
Install-Module Microsoft.Graph.Authentication -RequiredVersion 2.38.0 -Scope CurrentUser
Import-Module Pester -MinimumVersion 6.2.0 -Force
$result = Invoke-Pester ./tests -CI -PassThru
if ($result.Result -ne 'Passed' -or -not ($result.PassedCount -gt 0) -or
    $result.InconclusiveCount -ne 0 -or $result.NotRunCount -ne 0) {
    throw "Contract tests did not complete successfully. Result=$($result.Result), passed=$($result.PassedCount), inconclusive=$($result.InconclusiveCount), not run=$($result.NotRunCount), skipped=$($result.SkippedCount)."
}
```

CI uses the PowerShell supplied by the GitHub-hosted Windows and Ubuntu images
and fails if it is below the supported minimum. Intune endpoint payloads have
an explicit Windows PowerShell 5.1 service contract; authoring and publishing
tools use the repository baseline.

The Linux-only attestation producer fixture is deliberately skipped on Windows.
The validation gate allows skips alongside passing tests and rejects suites
with zero passing tests, inconclusive tests, or tests marked NotRun.

## Principles

1. Keep independently supported `azd` solutions in independent repositories.
2. Incubate solution-specific work in `azd-work-in-progress`.
3. Promote only proven, genuinely reusable behavior into this repository.
4. Vendor versioned components into consumers and record their provenance.
5. Preserve project-owned extension points; never silently overwrite drift.
6. Separate read-only validation from explicitly authorized delivery tests.
7. Reuse cached Microsoft/Azure authentication and never use device-code flow.

## Foundation scope

The first foundation release establishes:

- repository, lifecycle, validation, and component-management standards;
- versioned JSON contracts for component manifests, consumer locks, deployment
  receipts, deployment-validation reports, notification envelopes, and delivery
  results;
- a stable PowerShell [deployment-validation component](standards/deployment-validation.md#component-versions-and-adoption);
- a pilot Azure Monitor scheduled-query notification component that preserves
  solution-owned KQL and Logic App behavior;
- a pilot 512 MB Flex scheduled-poller host that preserves solution-owned API,
  checkpoint, and delivery behavior without forcing Log Analytics;
- a delegated Microsoft Graph session coordinator that proves context and token
  usability before reuse;
- pilot Maester azd hooks, target-context helpers, and optional Graph permission
  setup shared by the four Maester hosting templates;
- a pilot optional Maester report web app module with consistent identity,
  publishing, lock, and tag behavior;
- safe component synchronization and drift-validation tooling;
- a machine-readable consumer registry, repository-baseline, GitHub-governance,
  and catalog metadata contracts with read-only portfolio status audits;
- isolated-worktree preparation and guarded draft-PR publication of reviewed
  component updates;
- scheduled read-only drift surveillance across public consumers;
- a template skeleton that demonstrates the portfolio contract; and
- automated validation for the reference repository itself.

Notification envelope and delivery-result schemas, the shared Azure Monitor
scheduled-query/action-group boundary, and the Flex scheduled-poller host are
now versioned pilot components. Teams bots, Sentinel analytics/automation,
Logic App workflow behavior, and solution-specific polling code remain
extraction candidates until pilot adoption proves the correct boundaries across
multiple solutions.

## Layout

Track each solution's declared permissions with `azd-permissions.json`. See the
[permission tracking standard](standards/permission-requirements.md) and
[comparison tool guide](docs/permission-comparison.md) to inspect shared runtime
requirements and exact additions for another solution or optional feature.

Track work in the owning repository's GitHub Issues. See the
[Reference issue list](https://github.com/nathanmcnulty/azd-reference/issues)
and [contributing guide](CONTRIBUTING.md#issues-and-pull-requests).

```text
components/   Versioned component source and component manifests
docs/         Architecture and extraction decisions
examples/     Named, self-contained templates for reviewed deployment pilots
portfolio/    Consumer registry and repository baseline
schemas/      Machine-readable portfolio contracts
skeleton/     Starting point for a new independently supported solution
standards/    Normative portfolio conventions
tests/        Reference tooling and component tests
tooling/      Component synchronization and portfolio validation
```

Start with [Azure deployment check](examples/deployment-check/README.md) for a
resource-group-only deployment, read-only validation, and cleanup walkthrough.

## Using a component

First follow the [release acceptance procedure](docs/component-releases.md#confirm-attestation)
for the reviewed deployment-validation release. In a trusted local clone,
use the full commit returned by that invocation in `$accepted.revision`.
Stop if acceptance fails. Preview the sync against an isolated consumer checkout.

```powershell
./tooling/Sync-AzdComponent.ps1 `
  -Component deployment-validation `
  -Revision $accepted.revision `
  -TargetPath C:\GitHub\my-azd-solution `
  -WhatIf
```

Review the plan and [compatibility checks](standards/deployment-validation.md#compatibility-checks).
For an approved update, synchronize at the same accepted revision, validate
the consumer and commit the vendored files and `azd-components.lock.json` together.

The lock file is metadata. It is never executable and deployment must not fetch
the source repository.

For the everyday catalog process, start with the
[catalog validation maintainer guide](docs/catalog-validation-operations.md).
See [`docs/nomenclature.md`](docs/nomenclature.md),
[`docs/architecture.md`](docs/architecture.md), and the
[catalog validation implementation plan](docs/catalog-validation-implementation-plan.md)
before changing cross-repository catalog automation. The
[GitHub App proposal](docs/catalog-validation-app-proposal.md) is the deferred
alternative. For component lifecycle,
see [`standards/component-lifecycle.md`](standards/component-lifecycle.md).
For template discovery and concise repository-owned copy, see
[`standards/catalog-metadata.md`](standards/catalog-metadata.md). For GUI
deployment metadata, see
[`standards/gui-template-contract.md`](standards/gui-template-contract.md).
For immutable signed component tags and release attestations, see
[`docs/component-releases.md`](docs/component-releases.md).

See the source-only [stateless Foundry prompt-agent pilot](docs/foundry-stateless-agent.md)
for optional advisory inference and its qualification gates. The
[Exchange composition review](docs/exchange-component-composition.md) covers
read-only permission comparison and host compatibility.

## Portfolio status and updates

The [offline cost estimator pilot](docs/cost-estimator-pilot.md) evaluates three
reviewed solution profiles using fixed price fixtures and shows the same result
in the CLI and browser fixture.

Audit the registered local checkouts without fetching or executing consumer code:

```powershell
./tooling/Get-AzdPortfolioStatus.ps1 -PortfolioRoot C:\GitHub
```

To plan without changing any checkout, set `$approvedVersion` to the exact
deployment-validation version approved for the intended consumers in the
[registry](portfolio/consumers.json). Planning does not verify release acceptance.

```powershell
./tooling/Update-AzdPortfolio.ps1 `
  -Component deployment-validation `
  -Version $approvedVersion `
  -PortfolioRoot C:\GitHub
```

`Prepare` creates and validates isolated local worktree branches. The separate
publisher verifies origin tag provenance, atomically creates remote branches
with expected-absent leases,
and opens draft
pull requests containing validation and rollback evidence. Neither tool can
approve or merge a pull request, force-push, or mutate an active checkout. See
[`docs/portfolio-updates.md`](docs/portfolio-updates.md). For moving a complete
solution out of incubation, use the linked standalone promotion standard in
[`standards/standalone-promotion.md`](standards/standalone-promotion.md).

The cross-repository GitHub settings and Actions-policy audit is read-only.
Its dedicated App setup and operation are documented in the
[governance audit runbook](docs/github-governance-audit.md) and
[GitHub governance standard](standards/github-governance.md).
