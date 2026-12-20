# Deployment effect warning pilot

Run the same offline projection as text or JSON from the reference checkout with PowerShell 7.6+.

```powershell
./examples/deployment-effect-warnings/Get-DeploymentEffectWarning.ps1 -Template azd-device-cleanup -Phase rerun
./examples/deployment-effect-warnings/Get-DeploymentEffectWarning.ps1 -Template azd-pim -Phase teardown -Format Json
```

Both pins support `firstRun`, `rerun` and `teardown`. The example accepts
only those scenario selectors and reads checked-in fixtures. It loads no
template modules, runs no hooks, reads no environment settings and uses no
network. Phases select a scenario for review and convey no detected install
state. The first-run records cover the generic provision path, the rerun
records cover a repeated or interrupted provision, and teardown describes
down and its cleanup boundaries. Deploy-only and native PIM execution are
outside this mapping.

## Source and authority

| Mapping | Exact source | Authority in the template |
| --- | --- | --- |
| Device Cleanup | [PR #34 WIP pin](https://github.com/nathanmcnulty/azd-device-cleanup/tree/7f34b49503c287b9ef9fa0490d67b97b745beb92), repository root | `azure.yaml` routes both platform hooks. `scripts/preprovision.ps1` calls `Get-DeviceCleanupReview` and emits the version 3 `DEVICE_CLEANUP_PREVIEW`. Its typed ARM inputs, effective values and sources distinguish fresh, partial and linked cases. The hook still requires its own review reference, and postprovision implements the reconciliation. Teardown is documented in `docs/operations.md`; this revision declares no down hook. |
| PIM | [GUI bundled template pin](https://github.com/nathanmcnulty/azd-pim/tree/48bdbadb6a02c06fb4144e616ed9562b905b36ec), repository root | `New-AzdPimPlan` produces the existing plan from config and the supplied state. Generic postprovision writes it and branches on mode. `New-AzdPimReadPlan` uses the same planner with a constrained reader and null state. Generic predown uses tenant-matching saved state and its separate cleanup switch. |
| GUI discovery | [GUI PR #233](https://github.com/nathanmcnulty/azd-gui/pull/233), head `2e4fff5e5173cc7c1a4a4c68e891fbe913d608b9` | The discovery view describes pinned source and declared routing. The native selected-role PIM workflow has its own source, plan, approval and recovery boundaries. |

Reference authored these examples by inspecting the pinned source. Each effect
cites files relative to that exact repository root, with line anchors for
the effects below. The template code retains
authority over runtime effects and each producer retains authority over its
native preview, plan or state. Schema validity establishes the record shape.
It supplies no proof of publisher identity, matching checkout bytes, live
state or ownership. `owned` and `adopted` describe conditional branches
driven by the template's saved evidence. `retained` describes the cited
lifecycle branch. `unknown` means the relevant state or scope requires
producer evidence. `notApplicable` is used where the effect describes an
operation or deployment mode without an ownership assertion.

## Standalone rerun and teardown findings

- Generic PIM reruns in enforced mode can invoke Apply and mutate tenant
  policy. The hook exits early in plan mode and reaches
  `Invoke-AzdPimApply` with existing state in enforced mode.
  [Pinned postprovision hook](https://github.com/nathanmcnulty/azd-pim/blob/48bdbadb6a02c06fb4144e616ed9562b905b36ec/scripts/Post-Provision.ps1#L85-L100)
- Verified linked Device Cleanup reruns can restore missing vault RBAC or
  Graph app-role grants and republish the runbook. The hook checks the
  link and cadence, then publishes if generated content differs from the
  published copy or a draft exists.
  [Pinned grant reconciliation](https://github.com/nathanmcnulty/azd-device-cleanup/blob/7f34b49503c287b9ef9fa0490d67b97b745beb92/scripts/postprovision.ps1#L405-L419),
  [pinned publication branch](https://github.com/nathanmcnulty/azd-device-cleanup/blob/7f34b49503c287b9ef9fa0490d67b97b745beb92/scripts/postprovision.ps1#L467-L489)
- If previously configured, PIM tenant cleanup leaves the session-revocation
  app registration and service principal, Graph permissions, custom
  extensions, and custom-extension role links in place. Their existence is
  unknown. The teardown hook deletes solution-created Conditional Access
  policies and restores recorded properties of adopted policies.
  [Pinned cleanup documentation](https://github.com/nathanmcnulty/azd-pim/blob/48bdbadb6a02c06fb4144e616ed9562b905b36ec/README.md#L54),
  [pinned teardown hook](https://github.com/nathanmcnulty/azd-pim/blob/48bdbadb6a02c06fb4144e616ed9562b905b36ec/scripts/Pre-Down.ps1#L33-L58)

## Why a small projection

The existing [receipt](../../standards/deployment-receipts.md) records producer
assertions about operation intent and results. The
[validation report](../../standards/deployment-validation.md) records checks.
A warning before an operation may have neither. The pilot's versioned JSON
is a display projection of source-backed effects. It has no counts, check
outcomes, target IDs, configuration, approval data or ownership ledger. It
leaves the existing receipt and validation schemas intact.

Version 1.0 is confined to these two pins and the bundled fixtures. The closed
schema allows only registered effect codes, dispositions and evidence references.
Text is rendered from reviewed messages and shares the JSON's phase, source,
dispositions and evidence. Only the bundled mappings are trusted inputs.
Schema validation alone cannot establish that a code, disposition or file
belongs to a particular scenario. Review the mapping as a whole. No raw
preview, plan bodies, access tokens, connection strings, URLs, account
identifiers or review references enter either output.

## Adapter steps

1. Resolve the exact repository, commit and template directory through the
   existing [GUI preparation rules](../../standards/gui-template-contract.md)
   or an equivalent CLI source check. Use display warnings only when the
   actual runnable checkout still matches the reviewed source, including
   lifecycle files. A missing or changed pin, local edit, different execution
   lane or unsupported version leaves effects unavailable. Never infer an
   empty effect list from missing evidence.
2. The CLI can offer a separate local review command before provision or down.
   The GUI can display the same record beside the full pin and declared route
   before confirmation. Preserve unknown target state on a static mapping.
   Render registered messages as literal text. Treat all catalog commands and
   hook declarations as documentation in this surface. Display never invokes
   those commands or suggests executing them.
3. A future state-aware projection needs a registered adapter bound to the
   exact producer version, operation, execution lane, checkout, target and
   configuration. Device Cleanup can project a verified preview through a
   narrow adapter for its schema version 3; the existing hook also enforces
   its approval reference, so running it solely to display this warning is
   outside the pilot. A native PIM adapter would project the owned-reader
   plan under the GUI's existing read-session boundary. Use its proposed
   changes only, since its flags and actions cannot establish adoption or
   rerun ownership. Generic CLI PIM postprovision is too late for a
   pre-provision warning. Retain unknowns wherever the proper producer
   evidence is unavailable or stale.
4. The warning has no consent or execution meaning. Keep existing
   confirmations, state checks, recovery and lifecycle behavior in their
   owning implementations. Keep receipts and executed validation in their
   existing formats.

## Verification scope

The two mappings describe conditional behaviors observed in source, with live
scope and outcomes unknown. This pilot does not qualify a tenant, Device
Cleanup's WIP publication or activation, Graph enforcement or cleanup,
native desktop and terminal handling, or adapter integration.
