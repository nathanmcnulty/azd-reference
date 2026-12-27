# Maintaining standalone azd solutions

Each solution owns one deployable repository. Keep `azure.yaml`, the permission
manifest, the component lock and optional GUI manifest at the root. Put
deployment code under `infra/` and hooks under `scripts/`. An administrator
can run `azd init -t <template>` and `azd up` without access to Reference.

The PIM and Risk-Based CA pilot produced byte-identical packages from separate
repositories and from central authoring. Central authoring needed an extra
export step before initialization. With separate repositories, PIM could
adopt Azure Monitor notifications 0.2.0 while Risk stayed on 0.1.0 with
unchanged package and compiled infrastructure.

## Start or update a solution

Run from Reference with PowerShell 7.6. Use a new destination for scaffolding.
Add `-CliOnly` to omit the GUI manifest.

```powershell
./tooling/New-AzdSolution.ps1 -Name azd-example -Destination ../azd-example
```

Replace the sample resource group, partial permissions and validation checks.
The starter includes fast pull request checks and manual release publishing.
Keep issues in GitHub. Use the [maintenance skill](../skills/azd-maintain/SKILL.md)
for pre-merge testing. Retain ownership, cleanup and recovery state used by
runtime code. Report unexpected differences in the PR.

Edit reusable components here. After fetching the published component tags,
sync only consumers ready to adopt a change. For example, to preview a pin
when the matching component tag is available, run

```powershell
./tooling/Sync-AzdComponent.ps1 -Component azure-monitor-scheduled-query-notifications -Version 0.2.0 -TargetPath ../azd-pim -WhatIf
```

Repeat without `-WhatIf` and test the standalone consumer. The lock records
the resolved commit and file hashes. Use `-Revision` with a reviewed commit
for an unpublished candidate. Release each solution on its own schedule.

## Review and verification

Keep the common maintainer workflow in the [`azd-maintain` skill](../skills/azd-maintain/SKILL.md).
Contributors with the skill installed can invoke it from any portfolio
checkout. Other contributors can follow the linked source.

In each consumer, keep the local validation command and the deployment guidance
operators need after `azd init`. Keep solution-specific authority, consent,
and cleanup rules with that solution.

Use the PR and its check results for routine source review. Record a separate
artifact when a later step consumes it or an operator needs it to verify a
specific action. Keep records that bind a release to its source, establish
ownership, prevent duplicate effects, or support cleanup and recovery.

Use explicit approval where a step crosses an authority boundary, such as
publishing a release, changing repository enforcement, or enabling tenant
policy. Once approval covers the exact target and action, use the existing
record for validation and in-scope retries.

## Share resources and upgrade

PIM and Risk-Based CA can use the same independently managed Log Analytics
workspace. Keep it outside every solution resource group. Verify access, log
sources, retention and ingestion cost. In the GUI queue, select a workspace
and review each installation separately. The GUI lists visible workspaces,
so check ownership before selecting one. In the CLI, use the solution's
`scripts/Select-SharedWorkspace.ps1` to preview a choice and `-Apply` to
save the pair locally. Uninstall each consumer separately.

Follow [release guidance](../standards/release-integrity.md). The GUI reads
`azd-solution-update.json` on demand. The publisher describes the immediately
previous stable version. Skipped or unidentified versions need manual review.
Check permissions and migration notes even when only configuration changed.

From a Git-backed project with a separate trusted clone containing both
matching version tags, preview the source patch before applying it.

```powershell
./scripts/Update-Solution.ps1 -Source ../upstream -From v1.0.0 -To v1.1.0
```

Review the changes between tags. Repeat with `-Apply` only after resolving
conflicts. Inspect the working tree before running `azd up`. The helper
leaves `.azure/` in place. For a legacy version mismatch, compare the tagged
sources manually. The GUI can prepare a supported release in a new directory.
Neither route deploys automatically.
