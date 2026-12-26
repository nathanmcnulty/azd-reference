# Deployment validation standard

`scripts/Test-Deployment.ps1` is the portfolio convention for validating a
deployed solution. It is not an Azure Developer CLI built-in command.

## Component versions and adoption

Check the [component manifest](../components/powershell/deployment-validation/component.json)
for the source version and lifecycle status, the
[module manifest](../components/powershell/deployment-validation/Azd.DeploymentValidation.psd1)
for the required PowerShell version, and the consumer's `azd-components.lock.json`
for the revision it actually vendors.

At the [26 December 2026 source review](https://github.com/nathanmcnulty/azd-reference/tree/a44a1a46618e310525780bf146e0896f6ef60b35/components/powershell/deployment-validation),
the manifest marked **2.0.1** stable and the module declared the same
version. The latest signed component tag GitHub verified was [v2.0.0](https://api.github.com/repos/nathanmcnulty/azd-reference/git/tags/b719c0da5bd673b7e9f97051e9e3c6f7ed9f6915).
Its [target](https://github.com/nathanmcnulty/azd-reference/commit/bb4d9a26a093d6ee16b3b19f73619a70aecb3592)
predates the [duration fix](https://github.com/nathanmcnulty/azd-reference/commit/a5a14d4f772efc5bbaea1dbaca78b625133faedf).
The fix was source-only at review time. No
`component/deployment-validation/v2.0.1` tag existed.

Before adopting the fix, check the [published tags](https://api.github.com/repos/nathanmcnulty/azd-reference/git/matching-refs/tags/component/deployment-validation/)
and follow the [release acceptance procedure](../docs/component-releases.md#confirm-attestation).
A stable label or verified signature alone cannot establish acceptance.
Verify the exact signed tag, reviewed commit, manifest and attested bundle
with `Test-AzdReleaseIntegrity.ps1 -AcceptComponentRelease`. Use the returned
`revision` for synchronization, verify managed file hashes and review the
consumer's lock and vendored files together. Keep existing tags immutable.

### Compatibility checks

- **Runtime.** Version 2.0.0 raised the minimum to PowerShell 7.6. Before
  moving from 0.x or 1.x to 2.x, check the actual `pwsh` selected by each
  hook, runner and validation job. The [changelog](../components/powershell/deployment-validation/CHANGELOG.md)
  records the transition. Moving from 2.0.0 to 2.0.1 keeps the 7.6 minimum.
- **Durations.** Starting in 2.0.1, the module computes both `durationMs` and
  `checks[].durationMs` as nonnegative Int64 milliseconds. A future report
  start yields zero. The [report schema](../schemas/deployment-validation.schema.json)
  still specifies nonnegative integers without an Int32 ceiling. Keep schema
  1.0 for unbound reports and 1.1 for bound reports. Test readers, storage and
  exports with values above 2,147,483,647 ms. The [regression tests](../tests/DeploymentValidation.Tests.ps1)
  round-trip a 30-day report and a check of 2,147,483,648 ms through JSON.

### Bundled templates

On 26 December 2026 the [skeleton lock](../skeleton/azd-components.lock.json)
and [deployment-check lock](../examples/deployment-check/azd-components.lock.json)
both recorded **0.3.2**. Their hooks already require PowerShell 7.6, but the
vendored modules lack the duration fix. Each template needs a separate
synchronization decision after release acceptance.

## Required interface

```powershell
./scripts/Test-Deployment.ps1
./scripts/Test-Deployment.ps1 -Plan
./scripts/Test-Deployment.ps1 -TestDelivery
./scripts/Test-Deployment.ps1 -OutputPath ./reports/deployment-validation.json
./scripts/Test-Deployment.ps1 -PassThru
```

## Modes

| Mode | Authentication | Side effects | Purpose |
| --- | --- | --- | --- |
| `-Plan` | Prohibited | Prohibited | Explain checks, prerequisites, and proposed delivery probes. |
| Default | Reuse existing session | Read-only | Verify deployed state and negative security probes. |
| `-TestDelivery` | Reuse existing session | Explicitly allowed | Send clearly labeled smoke-test events and prove downstream delivery. |

Planning must not call cloud APIs. Default validation must not send messages,
create incidents, invoke callbacks, or mutate configuration.

## Authentication

Validation first tries existing CLI or module context. If a required session is
absent, provide the normal `az login`, `Connect-AzAccount`, or `Connect-MgGraph`
instruction. Never initiate, recommend, or fall back to device-code flow. Avoid
multiple login prompts by sharing the selected cached context across checks.

## Results

Each result conforms to `schemas/deployment-validation.schema.json` and contains:

- stable check ID and category;
- `Pass`, `Fail`, `Warning`, `Info`, `Skipped`, or `Planned` status;
- concise summary and allowlisted evidence;
- actionable remediation when appropriate;
- duration and side-effect classification.

Any `Fail` result causes a nonzero process exit after the report has been written.
Warnings and skipped checks remain visible but do not fail the process.

Reports use repository-relative paths, are gitignored, and must not contain
tokens, callback URLs, authorization query strings, or unreviewed command output.

## Optional management evidence binding

Unbound reports remain schema version 1.0. Supplying `EvidenceClass` and a
complete `EvidenceBinding` to `New-AzdValidationReport` emits schema version 1.1
and stores the typed record at
`environment.metadata.azdManagementEvidence`. Plan and verify reports use the
`validation` class with a `validate` operation; delivery mode uses the
`delivery` class and operation. The binding records an opaque project ID and
environment, Azure target, template source, and operation UUID.

`ManagementNextActions` accepts at most 20 registered code, owner, and priority
triples. A consumer may map those codes to app-owned text, but must not project
arbitrary metadata, report evidence, diagnostics, expected or actual values,
URLs, or HTML. Both the binding and check outcomes remain producer assertions.
They do not authenticate the report or prove mutation, delivery, or cleanup.

Schema 1.1 requires the complete namespace; schema 1.0 forbids it. Older readers
therefore reject bound evidence instead of treating it as an ordinary passed
1.0 report. Other environment metadata remains available to producers and is
not part of the management contract.

Use `New-AzdCheckFailure` for expected operational failures. Supply a stable,
allowlisted `failureCode`, safe details, and specific remediation; do not place
raw exception messages in reports. Unexpected exceptions remain reduced to the
exception type by the shared engine.

## Prerequisites

Use `-DependsOn` when a check must not run unless an earlier check succeeded.
The engine centrally skips dependent actions after a failed or skipped
prerequisite. Dependencies must name earlier, unique checks; invalid dependency
graphs fail before any action runs. `Pass`, `Warning`, and `Info` satisfy a
dependency. Plan mode still lists every check without executing prerequisites or
dependent actions.

Tenant, subscription, and identity-context checks must gate all cloud requests,
negative probes, and delivery actions that rely on that context.

## Hook placement

- Use `postprovision` when infrastructure or tenant configuration is sufficient.
- Use `postdeploy` when application code must be running.
- A hook may invoke the default read-only mode automatically.
- Delivery mode is never an automatic lifecycle hook.
- Do not rely only on `postup`; users may run provision and deploy separately.
