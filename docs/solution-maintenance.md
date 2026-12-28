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
Add `-CliOnly` to omit the GUI manifest. Add `-SharedWorkspace` when the
solution supports binding to an independently managed Log Analytics workspace.

```powershell
./tooling/New-AzdSolution.ps1 -Name azd-example -Destination ../azd-example
```

Replace the sample resource group, partial permissions and validation checks.
The starter includes a security policy, Bicep and JSON checks, and manual
source release publishing. Keep feature tests and deployment validation in
the solution repository.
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

## Sync adopted solution helpers

Use Reference's committed `tooling/solution` files as the source for the CLI
upgrade helper, shared workspace selector, and release notice generator. The
existing portfolio status command can inspect registered local checkouts:

```powershell
./tooling/Get-AzdPortfolioStatus.ps1 -PortfolioRoot .. -SolutionHelpers | Format-Table
```

For registered or unregistered checkouts, preview the exact helper changes and
then apply them explicitly:

```powershell
./tooling/Sync-AzdSolutionHelpers.ps1 -TargetPath ../azd-verified-id,../azd-entra-iga
./tooling/Sync-AzdSolutionHelpers.ps1 -TargetPath ../azd-verified-id,../azd-entra-iga -Apply
```

`outdated` means the clean file matches a previous Reference blob. Review its
reported blob IDs with `git diff <installedBlob> <referenceBlob>` from Reference,
then use `-Apply` to update it in place. Sync checks only the adopted helper paths,
including PIM's notice generator under `.github/scripts/`. It preserves CRLF
checkouts, leaves the index and component locks alone, and does not install
optional helpers. Run from a Reference checkout with history to recognize older copies.

`diverged` means the committed helper differs from known Reference history.
Review it in the solution, especially ZIP or legacy upgrades, workspace bindings,
and publisher-specific notices. Port applicable changes manually into those
variants. Missing, locally edited, untracked, or linked files are flagged
for review and stay in place. This report is opt-in and uses no component tag.
Consumer releases still follow their existing approval and provenance checks.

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
save the pair locally. For a new solution, use `-VariablePrefix` with the
prefix read by its own parameter mapping, such as `AZD_SAMPLE_WORKSPACE`.
The helper saves the `_RESOURCE_ID` and `_LOCATION` values together. Wire those
inputs and any GUI fields in the solution. Verify the delete set and uninstall
each consumer separately.

Follow [release guidance](../standards/release-integrity.md). The GUI reads
`azd-solution-update.json` on demand. The publisher describes the immediately
previous stable version. Skipped or unidentified versions need manual review.
Check permissions and migration notes even when only configuration changed.
The shared generator supports reviewed release inputs, an annotated tag with
an `Azd-Impact` trailer, and template-matched notices for existing publishers.
A template-matched notice requires manual review unless the publisher provides
an explicit impact. Tagged notices bind to the verified tag object when the
workflow supplies it.

From the root of an initialized project, use the helper from the exact reviewed
target release in a separate trusted Git checkout containing both tags.

```powershell
../upstream/scripts/Update-Solution.ps1 -Source ../upstream -From v1.0.0 -To v1.1.0
```

The common helper accepts repository-prefixed template identities and can
upgrade a tagged prerelease to the matching stable version. Preview checks
whether the patch applies. Resolve conflicts and repeat with
`-Apply` when ready. The helper works with ordinary `azd init` directories,
preserves existing LF or CRLF files, and leaves `.azure/`, reports, and
development workflows in place. Inspect the upgraded files before running
`azd up` separately.

Risk-Based CA uses the source publisher and this upgrade pattern. PIM uses
the same release notice generator with its own deployment ZIP, attestation
workflow and handling for its historical v1 template. Those release and
migration steps belong with PIM. The GUI can preview and apply a verified
transition for the two CLI pilots. Other consumers can use the local helper.

## Stage a manual solution update notice

Use the Reference command for Maester Azure Automation, Azure DevOps,
Container Apps Job, and Function App, plus Santa, Entra IGA, and MyWorkID.
Run it with Python 3.9 or later and Git from the Reference checkout.

Select a stable annotated tag from the consumer's existing release process.
Use the full tag **object ID** recorded during release review, along with a
complete local clone of the canonical repository with its stable release tags
and history. The selected tag must declare the matching template and version
in `azure.yaml`, and its annotation must contain release notes and a single
`Azd-Impact` trailer. The generator compares the immediately previous stable
tag and checks its ancestry. Keep the local tag set complete so that comparison
uses the intended predecessor.

Use a separate, existing staging directory for this release. For example,
with `reviewed_tag_object` set to the independently reviewed ID:

```bash
python3 -B tooling/solution/prepare_update_notice.py prepare \
  --consumer azd-santa --source ../azd-santa --tag v0.2.0 \
  --tag-object "$reviewed_tag_object" --staging-dir ../santa-v0.2.0-staging

python3 -B tooling/solution/prepare_update_notice.py validate \
  --consumer azd-santa --source ../azd-santa --tag v0.2.0 \
  --tag-object "$reviewed_tag_object" --staging-dir ../santa-v0.2.0-staging
```

`prepare` creates `azd-solution-update.json` and refuses to overwrite an
existing file. `validate` checks that the staged bytes match the notice
generated from the reviewed tag and local stable tag set. The notice uses LF
line endings on all platforms. Prereleases skip
notice generation. An existing notice on the prerelease path is an error
because it could be attached to the wrong release.

The source clone's tagged generator must match the canonical Reference copy
apart from LF or CRLF line endings.
The command runs the Reference copy against a temporary view of Git objects,
so local checkout changes and scripts cannot participate. The command works
offline and leaves the source clone and its tags intact. The staged file is
local output for review under the consumer's existing publishing process.
