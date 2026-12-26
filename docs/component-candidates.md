# Component candidate inventory

The initial portfolio review found useful duplication, but most runtime patterns
do not yet share one safe abstraction. This inventory records the intended
boundaries without promoting them prematurely.

## Permission metadata and current lifecycle boundaries

Use the [permission tracking standard](../standards/permission-requirements.md)
and [comparison guide](permission-comparison.md) alongside component manifests
and immutable consumer locks. The registry records declared requirements and
known gaps. It does not inspect effective grants or provide deployment input.
Optional features preserve their principal, phase, exact scope and evidence
state; the union of optional requirements is not a grant recommendation.

Current main manifests classify `deployment-validation@1.1.1` as stable;
`notification-contracts@1.0.0`, `graph-delegated-authentication@0.1.1`,
`maester-azd-hooks@0.1.6`, `maester-report-webapp@0.2.0`,
`azure-monitor-scheduled-query-notifications@0.1.0` and
`flex-scheduled-poller-host@1.0.0`, `intune-remediations@0.1.6`,
`security-automation-runtime@0.1.7` and `security-automation-host@0.1.5` as pilots; and
`deployment-receipt@0.2.1` as a candidate. Versions and lifecycle labels are
evidence of their respective contracts, not blanket deployment or release approval.

The host's [PowerShell 7.6 runtime boundary](security-automation-host-runtime.md)
is a source-only update. Existing immutable consumer locks continue to identify
their adopted version until a separately reviewed update.

The permission schema, registry and comparison tool were reconciled separately
from preserved security host/runtime and Intune collection component work. A
later source-only packet imports the exact reviewed Intune Remediations 0.1.6
component and tests from `e5265492a949f2e111d3dac88d043b4f63175d3a` as a
pilot. Existing AV and Firewall locks continue to pin that immutable revision;
no consumer update, component tag or release is part of the import. Their live
evidence qualifies the reusable publication/readback boundary, not complete
endpoint inventory, delivery, policy migration or enforcement acceptance.

The historical REF-011 import qualified 20 security host/runtime component and
test paths as source-only pilots. At that stage the host remained 0.1.4.
Runtime 0.1.7 binds the Automation
package blob to the exact lowercase SHA-256 ZIP leaf before authentication or
download and manages the current hardened permission schema under a new version.
The initial four-consumer adoption pinned runtime 0.1.7 to canonical
Reference revision `1d126470ec0144820bd89e0eebb588cc183b6fbd`; their host
0.1.4 and Intune 0.1.6 pins are unchanged. All 48 managed runtime targets match
their locks, and a combined package verified four solutions, one source revision,
one runtime revision and 123 declared file hashes. Shared-host identities,
lifecycle isolation, actual Function/Automation/Logic App operation, endpoint
policy convergence and component release remain separate qualification gates. Teams
personal-bot and managed-connector extraction still needs the delivery and
lifecycle evidence described below.

Historical aggregate branches, dirty quality lineages and other preserved
working copies were intentionally not absorbed or mutated. Retained runtime
0.1.6 snapshots should not enable Automation or Logic App jobs until their
lineage is selected and upgraded; new work should start from verified merged
main. The source validation finding does not establish deployed exposure.

The later reviewed four-consumer adoption pins host `0.1.5` to
`1f13ea06085fd1c7309a2b87601fd7dc5688355e` and runtime `0.1.7` to
`1d126470ec0144820bd89e0eebb588cc183b6fbd`. The current host selects PowerShell
7.6; earlier host versions and the 123-file package above remain historical
evidence. The [extraction and isolation boundaries](security-automation-host-runtime.md#extraction-and-isolation-boundaries)
record independently deployable engines, deliberately shared combined-host
identity/process/state, failure completion and deployment-owned teardown. Their
source review does not release components or qualify enabled hosts, effective
permissions, live cleanup or endpoint outcomes.

## Sysmon deployment

The public `nathanmcnulty/azd-sysmon` consumer vendors
`graph-delegated-authentication@0.1.1` for its optional Intune publisher. Its
Sysmon package builder, endpoint installer, Windows Event DCR, and target-selection
policy remain solution-owned until another consumer proves a reusable boundary.
Upstream configuration XMLs use their own release/hash manifest and retain their
original license; they are not relicensed as an azd-reference component.

## Teams transports

| Transport | Security and operating model | Current reference |
| --- | --- | --- |
| Teams Workflow/webhook URL | Anonymous HTTPS endpoint protected by a bearer URL. The URL is a secret and must never appear in receipts or logs. | `azd-risk-based-ca`, `azd-pim`, `azd-device-notifications` |
| Logic Apps Teams managed connector | Azure API connection with one-time user OAuth consent, connection readiness, workflow enablement, and delivery-run proof. | `azd-risk-based-ca`, `azd-emergency-access`, `azd-entra-health-monitoring` |
| Bot Service proactive delivery | Teams app installation, Bot Framework authentication, stored conversation references, and proactive personal messages. | `azd-device-notifications`, `azd-auth-notifications` |

These transports may share message and delivery-result schemas. They must remain
separate deployable components.

`azd-auth-notifications` is now a second consumer of the personal Bot Service
pattern. Both consumers should continue to own their Bot manifest, card content,
route policy, state schema, catalog publication, and installation workflow while
their recipient-visible delivery evidence is incomplete. Reconsider a narrowly
scoped `teams-personal-bot-lifecycle` component after both solutions prove a
human-visible personal receipt and converge on tenant-bound conversation capture,
safe provider-result taxonomy, ownership receipts, and propagation handling.

## Monitoring terminology

Modules in `azd-pim` and `azd-risk-based-ca` currently described as Sentinel
notifications primarily deploy `Microsoft.Insights/scheduledQueryRules` over Log
Analytics. Their future component name is **Azure Monitor scheduled-query alert**.

Reserve **Sentinel** for `Microsoft.SecurityInsights` analytic rules, incidents,
automation rules, and incident-triggered playbooks. `azd-emergency-access` is the
current reference for that pattern, and it remains local until a second consumer
proves a stable boundary.

## Promotion order after the validation pilot

`deployment-validation@1.1.1` is the current stable component. Version 1.0.0 was
the first stable release; its initial three adopted consumer shapes proved
managed-file ownership, drift detection, isolated update preparation,
repository-owned validation, and commit-only rollback. Version 1.1.1 adds the
optional 1.1 management-evidence binding while retaining schema 1.0 output.

Auth Notifications was the fourth adopted 1.0.0 consumer and also adopts
`notification-contracts@1.0.0`. Its registered pilot remains independently
deployable and uses a repository-owned offline adapter for the same npm, Bicep,
and Git checks as its validation workflow. Registration does not make catalog
validation required or authorize a component upgrade.
The reviewed local consumer lock now pins `deployment-validation@1.1.1` to
`0c96cc89c554ffc3b3ca82ceda12da6591e816c1` and
`notification-contracts@1.0.0` to
`bc2cf2aad4ff5ebadabe8fd0f0efcf71d94d0e0f`.

### Deployment-validation 1.1.1 upgrade decisions

All four consumers completed separate 1.1.1 adoption reviews and retain
their unbound schema 1.0 domain validation contracts. Each upgrade needs its
own consumer review because 1.1.1 adds an
evidence-binding contract and managed-file changes rather than a metadata-only
release.

| Consumer | Current lock evidence | Decision |
| --- | --- | --- |
| Auth Notifications | Reviewed local `deployment-validation@1.1.1` at `0c96cc89c554ffc3b3ca82ceda12da6591e816c1` | Adopted locally after independent review, zero-provider plan smoke and full offline validation. Existing schema 1.0 reports and notification-contracts 1.0.0 remain unchanged. |
| Device Notifications | Reviewed `deployment-validation@1.1.1` at `0c96cc89c554ffc3b3ca82ceda12da6591e816c1` | Adopted in a separate reviewed packet with full offline validation; notification-contracts 1.0.0 and the domain adapter remain unchanged. |
| Emergency Access | Reviewed `deployment-validation@1.1.1` at `0c96cc89c554ffc3b3ca82ceda12da6591e816c1` | Adopted in a separate reviewed packet with full offline validation; graph-delegated-authentication 0.1.1 and the domain adapter remain unchanged. |
| PIM | Reviewed local `deployment-validation@1.1.1` at `0c96cc89c554ffc3b3ca82ceda12da6591e816c1` | Adopted locally after independent review and full offline validation. Schema 1.0 output remains explicit; unrelated Flex-host and attribute edits are preserved. |

Remaining promotion order:

1. Notification envelope and delivery-result schemas: available as the
   `notification-contracts@1.0.0` pilot component.
2. Azure Monitor scheduled-query alert and action-group receiver modules:
   available as the `azure-monitor-scheduled-query-notifications@0.1.0` pilot
   component.
3. Flex Consumption host and durable Blob state: available as the
   `flex-scheduled-poller-host@1.0.0` source-only pilot component. The
   [Node.js 26 migration](flex-scheduled-poller-host.md#nodejs-26-migration)
   requires compatible consumer packages. Identity-only storage remains opt-in.
   Native Node.js 26 qualification, adoption and release remain pending.
4. Teams managed-connector authorization and delivery proof.
5. Application-role planning beyond the delegated Graph authentication component.
6. Polling contracts and fixtures; shared runtime only after compatible state and
   credential interfaces exist.

Keep KQL, Adaptive Card content, domain event normalization, PIM custom-extension
behavior, Sentinel analytic rules, and Teams Bot domain integration solution-owned
through the initial pilots.

## Maester hosting templates

The four Maester hosting shapes share two pilot components while retaining their
host-specific runners and provisioning behavior:

- `maester-azd-hooks@0.1.6` carries the shared azd lifecycle hooks,
  target-context helpers, and optional Graph permission setup. When the optional
  Web App is enabled, its wizard rejects blank, malformed and nil security-group
  IDs and normalizes a valid value to GUID `D` format before the first
  environment write. It does not query or create groups, verify directory-object
  properties, or change Graph permissions; the disabled path does not require or
  persist a group ID.
- `maester-report-webapp@0.2.0` carries the optional report web app resources,
  publishing controls, host identity permission, tags, and delete lock.

The Linux report host selects [App Service Node.js 26 LTS](https://azure.github.io/AppService/2026/11/11/dotnet11-python315-node26-ga.html)
with `NODE|26`. Azure manages the patch version. Node 26.15.1 is the local
test runtime. The [built-in PM2 process manager](https://learn.microsoft.com/en-us/azure/app-service/configure-language-nodejs#configure-nodejs-server)
serves the published static files from `/home/site/wwwroot` in the foreground
with SPA fallback. The startup command reads `PORT` from App Service, so it
does not depend on PM2's default port. It requires no package install,
Corepack, Python, global Application Insights SDK or GNU-specific shell tools
on the leaner Ubuntu 26.04 image. Verify the managed image's PM2 and port
binding during separate host qualification.

The Bicep path, inputs and outputs are unchanged. The SKU remains caller
controlled, including `B1` when selected and `F1` when omitted. Azure
Automation, Azure DevOps, Container Apps Job and Function App still lock
the report module at `0.1.1`. Adoption requires a separately reviewed sync
of the managed file and lock to an immutable Reference revision. This
source change leaves their locks, desired versions, Caddy deployments and
the Static Web Apps managed API runtime (`node:22`) untouched.

Maester module execution is pinned independently to the stable `2.2.0` release.
All four standalone hosts now pin `maester-azd-hooks@0.1.6` to immutable
Reference revision `a09cac311aac7362f56d2a31833ed90ce5812649`; their 36
managed component files (32 hook files and four report-webapp files) match their
locks. Azure Automation, Container App Job, Function App and Azure DevOps
passed 48, 43, 42 and 39 repository tests respectively. A separate nine-case
suite exercised GUID validation against the actual Azure DevOps vendored bytes.
Each host also passed its four PR checks and both
post-main validation workflows. The `maester-report-webapp@0.1.1` pins and host
specific runners remain unchanged.

Each host permission manifest is partial and source-bound. It records 24 proven
requirements: eight Minimal application roles, eleven Extended additions, four
deployment-operator delegated scopes used by the shared grant helper, and
optional `Mail.Send`. Azure RBAC, host-specific setup authority, Exchange,
Teams, optional Azure/report-webapp operations and cleanup remain explicit gaps.
These manifests do not prove tenant consent or effective grants.

The two reference components remain pilots. Source and immutable consumer
adoption do not create a component release, catalog enforcement, live host
execution, directory-group verification or lifecycle acceptance.
