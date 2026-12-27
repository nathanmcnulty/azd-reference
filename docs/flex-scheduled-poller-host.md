# Flex scheduled-poller host

`flex-scheduled-poller-host@1.0.0` is a pilot Bicep component for small scheduled
pollers that need a Flex Consumption Function App and durable Blob state without
an unrelated Log Analytics deployment.

## Managed boundary

The component owns:

- one Standard LRS Storage account with deployment, state, and dead-letter
  containers;
- one scale-to-zero Linux Flex Consumption plan and Node.js 26 Function App;
- a system-assigned managed identity with the compatibility Blob Data Contributor
  role or the opt-in host Blob Data Owner role;
- the Function host and deployment-storage settings; and
- generic `AZD_POLLER_*` state settings consumed by solution-owned poller code.

The default instance size is 512 MB and the default maximum instance count is
one. Consumers should optimize API projection, page size, overlap, and in-memory
processing before increasing memory. The supported Flex sizes remain available
as explicit overrides when measured evidence shows that a larger instance is
required.

The component deliberately does not create Application Insights or a Log
Analytics workspace. A consumer may add independently governed telemetry, but a
poller does not acquire that cost or ownership boundary merely by adopting this
host.

Resource and container names are inputs so an existing consumer can adopt the
component without replacing resources or abandoning its durable state. The
three setting-alias arrays support a bounded in-place package migration: keep
the old names for the first component adoption, deploy code that reads the
generic `AZD_POLLER_*` names, and remove the aliases in a later reviewed update.
Wrappers must also pass their existing Blob soft-delete retention explicitly
during adoption; the component default is seven days and must not silently
shorten a consumer's established recovery window.

## Solution-owned behavior

Consumers retain their Graph or other API endpoint, application permissions,
timer schedule, query and projection, transformation, checkpoint schema,
deduplication rules, initial-history policy, notification content, and delivery
transport. Additional settings are passed through the secure
`applicationSettings` object; component-owned host and storage settings take
precedence because the component emits them last. If alias arrays repeat a
name, the later state or dead-letter mapping wins deterministically. Consumers
must use unique, non-reserved aliases so the migration contract remains
unambiguous; the compiled migration fixture verifies the emitted ordering.

The compatibility default keeps shared-key access enabled because the Flex host and
One Deploy storage configuration use connection-string settings. The Function
identity uses Blob RBAC for application state access. Removing the host and
deployment connection strings is available through the opt-in mode introduced
in 0.2.0, with separate native qualification and adoption gates.

The first reviewed shapes are the PIM audit poller and the Entra risk-detection
poller. Their host infrastructure is compatible, but their application behavior
is not. This component therefore shares the infrastructure without forcing a
premature common runtime library.

## Node.js 26 migration

Version 1.0.0 is a **source-only pilot**. The runtime change requires a
major version because consumers must qualify their application packages for
Node.js 26. The Bicep inputs and outputs are unchanged. The component continues
to use Linux Flex Consumption (FC1). [Azure Functions supports Node.js 26 on
Linux](https://learn.microsoft.com/en-us/azure/azure-functions/supported-languages)
and [lists it for Flex Consumption](https://learn.microsoft.com/en-us/azure/azure-functions/flex-consumption-plan).
The host requests major `26`. Azure selects the worker patch. Legacy Linux
Consumption cannot use this runtime.

1. In a disposable checkout, align the consumer's build, CI, dependencies and
   tests with Node.js 26.x LTS. Rebuild the Function package, including any
   native dependencies for Linux. The reviewed LTS baseline is 26.15.1.
2. For source review, stage the exact candidate commit with
   `Sync-AzdComponent.ps1 -Component flex-scheduled-poller-host -Revision <commit> -TargetPath <checkout>`.
   Check the lock revision and file hash, run `Test-AzdComponentDrift.ps1` and
   compile the consumer root. Preserve resource names, container aliases,
   retention, scaling and schedules. Keep the existing storage mode. Review any
   identity or RBAC migration separately.
3. Consumer adoption requires its own review and an approved immutable component
   version. Before any separately authorized deployment, review a no-delete
   what-if. Qualify host indexing, timers, checkpoint continuity and delivery
   with the matching package. Roll back the consumer commit and its matching
   package together if required.

No consumer update or release is implied. The historical trials below cover
earlier host versions and provide no Node.js 26 runtime acceptance.

## Opt-in identity-only storage

Set `identityOnlyStorage=true` explicitly in the consumer-owned wrapper after
reviewing storage/runtime requirements. The default false preserves shared-key
host/deployment settings, resource names, aliases, retention and the original
Blob Data Contributor role.

Identity mode disables Storage shared keys, uses actual Blob/Queue/Table service
endpoints and `AzureWebJobsStorage__credential=managedidentity`, and configures
Flex deployment storage with `SystemAssignedIdentity`. It emits no host or
deployment connection-string setting. ARM's lazy `if` confines `listKeys` to the
unselected compatibility branch. See [Microsoft's identity connection guidance](https://learn.microsoft.com/en-us/azure/azure-functions/manage-connections?pivots=functions-auth-identity&tabs=host)
and [Flex infrastructure guidance](https://learn.microsoft.com/en-us/azure/azure-functions/functions-infrastructure-as-code).

Storage Blob Data Owner is scoped to the one shared storage account and assigned
to the Function's system identity. Host, deployment, checkpoint and dead-letter
data share that identity/account; its effective role covers all containers.
This is not isolation between those purposes. Identity mode adds no redundant
Contributor grants. Deployment operators separately need resource and scoped
role-assignment authority; metadata does not authorize grants.

Only identity mode filters injected settings and aliases whose names, after case
folding and colon-to-double-underscore normalization, start with
`AzureWebJobsStorage`, `DEPLOYMENT_STORAGE_CONNECTION_STRING`, `AZD_POLLER_` or
`AZURE_ENV_NAME`. Legacy keys, client-ID/credential overrides and reserved case
or colon variants, including duplicate aliases, are removed before component
values are emitted. Non-reserved settings/aliases retain existing ordering;
legacy mode retains original pass-through behavior. Do not use reserved aliases.
The exact legacy names `AzureWebJobsDashboard` and
`WEBSITE_CONTENTAZUREFILECONNECTIONSTRING`, and the Flex-unsupported deployment
override `WEBSITE_RUN_FROM_PACKAGE`, are also filtered in identity mode. Other
solution-owned secure application settings remain allowed; this boundary does
not promise that arbitrary application settings contain no secrets.

The documented host minimum covers the timer shape. Extra bindings, Durable
Functions and diagnostic Table writes can require additional roles; these are
consumer-owned gaps. Compiled roles depend on the Function identity. Deployment
completion does not prove RBAC propagation, OneDeploy or timer readiness; do not
add a Function-to-role dependency cycle to claim readiness.

PIM and risk fixtures preserve their exact 0.1.0 wrapper/lock shapes, naming,
application settings, aliases and 7/14-day retention without changing consumers.
Offline compilation verifies the template shape. Native runtime checks and
independent review are separate gates, and an immutable release requires
separate authorization. Version 1.0.0 remains a source-only pilot.

### Package upload, host indexing, and execution

In [Flex Consumption package deployment](https://learn.microsoft.com/en-us/azure/azure-functions/functions-deployment-technologies#flex-consumption-package-deployment),
upload completion shows that the package reached deployment storage. Host
readiness requires a running host that indexes the expected functions.
Authenticated invocation, scheduled timer execution, and state readback each
require their own runtime observations.

Three trials on 2026-10-18 recorded distinct results with the 0.2.0 pilot:

- Both fresh PIM- and risk-shaped synthetic fixtures uploaded successfully.
  Trigger synchronization returned HTTP 503 and neither expected fixture
  function indexed. The cause remained unresolved. [Initial trial](https://github.com/nathanmcnulty/azd-reference/pull/113)
- A fresh PIM-shaped retry with a wider extension bundle range reached a running
  host and indexed both fixture functions. The timer stayed disabled, so this
  trial established indexing only. [Startup retry](https://github.com/nathanmcnulty/azd-reference/pull/115)
- Both fresh synthetic shapes later rejected anonymous requests and accepted
  authenticated requests. Each produced a scheduled timer receipt and verified
  synthetic Blob state readback across one restart. These observations cover
  the tested fresh fixtures. Production workloads, scale-out timer coordination,
  and consumer adoption remain separate. [Fresh-host execution](https://github.com/nathanmcnulty/azd-reference/pull/116)

**Extension bundle diagnostic, 2026-12-20.** The public CDN version index
returned 99 entries, with no match for the original `[4.36.0,4.36.1)` range.
The direct `4.36.0` Linux x64 and legacy ZIP URLs both returned HTTP 200,
and GitHub lists a Linux-only release. [Bundle index](https://cdn.functions.azure.com/public/ExtensionBundles/Microsoft.Azure.Functions.ExtensionBundle/index.json) · [4.36.0 release](https://github.com/Azure/azure-functions-extension-bundles/releases/tag/4.36.0)

The reviewed Functions host code probes local bundles first. When it consults
the CDN, it filters the index using the configured range. If the index has no
match, that path returns without attempting a ZIP download. A direct ZIP
response shows artifact reachability, and CDN selection requires a matching
index entry. [Local probing and download](https://github.com/Azure/azure-functions-host/blob/62bf2c59b3968ce0a27cc93b4c638b5fbfb4a89d/src/WebJobs.Script/ExtensionBundle/ExtensionBundleManager.cs#L100-L119) · [CDN version selection](https://github.com/Azure/azure-functions-host/blob/62bf2c59b3968ce0a27cc93b4c638b5fbfb4a89d/src/WebJobs.Script/ExtensionBundle/ExtensionBundleManager.cs#L301-L335)

The October startup retry resolved `4.39.1` with `[4.0.0,5.0.0)` and indexed both
PIM fixture functions with the timer disabled. The later execution trial used
the wider range on fresh fixtures. The original trigger-sync HTTP 503 remains
unexplained. For a recurrence, check the effective bundle range, the index seen
by the host, local bundle availability, the resolved version, and host startup
logs before attributing the failure. [Investigation](https://github.com/nathanmcnulty/azd-reference/issues/112)

### In-place migration and rollback

Role conditions select grants for a fresh deployment; they do not delete an
existing assignment under ARM Incremental deployment. Moving a legacy account
to identity mode can retain the original Contributor assignment, and reverting
to legacy mode can retain Owner. A code rollback is not an RBAC rollback.
Inspect and explicitly reconcile the exact account's assignments under separate
review before adopting or rolling back a deployed consumer. The component does
not delete assignments automatically. [In-place migration acceptance](https://github.com/nathanmcnulty/azd-reference/issues/122)
requires a separate existing-host trial that verifies state and checkpoint
continuity, effective identity access, and exact role reconciliation through
migration and rollback.

**Existing-host migration and rollback trial, 2026-12-20.** A disposable Flex
host moved from compatibility mode to identity-only storage and back using
the same Function App, plan, storage account, containers, and system-assigned
identity. Migration retained the account-scoped Storage Blob Data Contributor
assignment until explicit removal left Storage Blob Data Owner for the
Function identity. On rollback, compatibility redeployment restored
Contributor, and explicit removal of the retained Owner assignment left
Contributor alone. Before writing new synthetic state during migration and
again during rollback, authenticated probes verified the original checkpoint
and dead-letter state. The final reread verified the original and new
checkpoint, dead-letter, and scheduled timer receipts.

The same OneDeploy record remained active. Reads using the Function's managed
identity returned the same package Blob name hash, content SHA-256, ETag, and
Last-Modified in the baseline, migrated, and rolled-back configurations. The
provider-stored archive and the submitted ZIP had different SHA-256 values.
The readback applies to the stored Blob.

Distinct scheduled timer receipts were verified in the baseline, migrated,
and rolled-back configurations. The compatibility baseline and rollback each
had a new scheduled receipt after the first paused runtime readback, as did an
earlier compatibility trial. The qualifying windows with no new receipts
lasted 85.3 seconds at baseline, 91.8 seconds in identity-only mode, and 87.5
seconds after rollback, as measured by the controller. After reading back the
paused setting from the runtime, check for new timer receipts across at least
one complete schedule interval before changing storage mode or roles. If
another receipt appears, start a fresh full interval from the next paused
readback.

Cleanup verified that the disposable resource group, Function App, plan,
storage account, and both recorded role assignments were absent. Microsoft
Graph readback confirmed that the system-assigned identity was absent.

Before wider adoption of identity-only storage, qualify the host, deployment
and checkpoint identity and RBAC boundaries with the PIM and Risk-Based CA
consumer shapes. Preserve solution-owned state and delivery, and apply the
migration and rollback procedure above to any existing host. This is the
remaining adoption follow-up from REF-004.
