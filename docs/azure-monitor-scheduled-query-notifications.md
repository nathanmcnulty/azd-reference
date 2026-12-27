# Azure Monitor scheduled-query notifications

`azure-monitor-scheduled-query-notifications@0.2.0` is a pilot Bicep component
for routing Azure Monitor scheduled-query alerts to a solution-owned Logic App.
It reflects the compatible boundary currently present in the PIM and risk-based
Conditional Access solutions.

## Managed boundary

The component manages two independently callable modules:

- `logic-app-action-group.bicep` creates one enabled global action group with a
  Logic App receiver, the Logic App's HTTP trigger callback URL, and the common
  alert schema enabled.
- `scheduled-query-alert.bicep` creates one enabled scheduled-query rule over a
  supplied Log Analytics workspace. The rule uses `Count > 0`, one failing
  period out of one evaluation period, and a supplied action group.

The consumer continues to own the Logic App workflow and authorization model,
KQL, resource names, alert display text, cards or other message content,
storage, deduplication, delivery behavior, and application runtime. Callback
URLs remain deployment-time secrets and are never exposed as module outputs.

## Consumer differences

Consumers supply `autoMitigate`, `evaluationFrequency`, `windowSize`, and
`dimensions`. This preserves the two reviewed shapes without embedding their
policy:

| Shape | Automatic mitigation | Frequency | Window | Dimensions |
| --- | --- | --- | --- | --- |
| PIM activation | `true` | `PT5M` | `PT5M` | Activation event, correlation, actor, and role |
| Entra risk | `false` | `PT5M` | `PT10M` | Notification envelope |
| Automation diagnostics | `false` | `PT5M` | `PT30M` | Solution-owned |

Resource names, KQL, and dimension definitions are inputs so the component does
not determine security policy or notification content.

All required identifier, display, description, query, location, and resource-ID
strings reject empty values. The pilot permits `PT5M` evaluation frequency and
`PT5M`, `PT10M`, or `PT30M` window size. The default remains `PT5M`.

Automation diagnostics can arrive 15 minutes after their event timestamp,
according to [Microsoft's ingestion guidance](https://learn.microsoft.com/azure/automation/automation-manage-send-joblogs-log-analytics).
A ten-minute event-time window can therefore miss delayed records. Automation
consumers can choose `PT30M` to allow for that delay and the next five-minute
evaluation. This is a practical margin, not a guaranteed ingestion bound or
notification delivery guarantee. A longer lookback keeps matching records visible
for longer; consumers still own mitigation, deduplication, and delivery policy.
The Automation fixture verifies compiled parameter flow without a Logic App or
receiver. Native acceptance and notification claims require their own evidence.

On 2026-10-16, the actual compiled Automation fixture deployed one `PT30M` rule
against a disposable lab workspace and an empty action group. ARM readback
verified the query, `PT5M` frequency, `PT30M` window, mitigation policy, symbolic
targets, and receiver-free routing. Azure Monitor then reported `Fired` for that
exact rule and workspace over an ingested synthetic Automation failure. This
qualifies that bounded provider/evaluation path; recipient delivery and
deduplication were not exercised. All owned test resources and the managed
identity were verified absent afterward, with no recoverable workspace tombstone.
The [historical REF-015 record](https://github.com/nathanmcnulty/azd-reference/blob/7a9acb61881b9be057f17e8c39d97ca9f68c0679/docs/backlog.json#L607) records the receipt hashes. This does not publish a
release tag or promote the component to stable.

The Bicep 0.42.1-compatible contract does not claim that a non-empty string is a
structurally valid Azure resource ID. Consumer wrappers must pass resource IDs
from symbolic resources or module outputs, as the checked PIM and risk fixtures
do. Compiled-template assertions verify those expressions and dependencies, and
Azure what-if plus resource-provider validation remain required before adoption.
This limitation is preferable to accepting a hand-written ID as proven merely
because it passes an incomplete string pattern.

## Pilot adoption

Vendor the component using the normal synchronization tooling after a reviewed
`component/azure-monitor-scheduled-query-notifications/v0.2.0` tag exists.
Adoption must preserve the consumer's existing resource IDs and properties.
Before merging a consumer update, run its full repository validation and an
Azure what-if against the intended environment; any delete or replacement of
an existing workflow, action group, or scheduled-query rule blocks adoption.

Promotion to stable requires successful deployment and delivery evidence from
both consumer shapes. A local Bicep build proves syntax and type compatibility,
not Azure deployment behavior or Teams delivery.
