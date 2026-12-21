# Maester shared configuration restoration

[Reference #136](https://github.com/nathanmcnulty/azd-reference/issues/136) requires a
concurrency contract before restoring changes to adopted objects. This design
covers configuration and delegated grants recorded as mutations on shared
objects. The lifecycle protects their parents and leaves uncovered shared
mutations visible as cleanup blockers. The [offline planner](shared-restoration-concurrency-contract.md)
compares captured application and grant values and can identify a review candidate.
It also compares the safe App Service auth projection to detect drift. The
projection cannot establish the complete provider write boundary, so a match
remains blocked. A review candidate carries no execution authority. Recovery
of the resource group and lifecycle reset belong to
[#135](https://github.com/nathanmcnulty/azd-reference/issues/135).

## Exact scope and snapshots

Read the selected provider cloud and tenant under an explicit verified
operator. For ARM, verify the exact selected subscription and Enabled state
before reading the site. Bind the plan to the solution, named environment,
original generation and operation ID, journal digest, provider, exact target
and API version. Protect the external administrator setup client across
application object ID, app ID and service principal ID. Also protect the
external access group and any independently identified protected identities.
Verify the provider relationships when IDs in different namespaces refer to
the same object. A matching name, client ID alone, or journal locator conveys
no ownership.

| Journal kind | Exact provider identity | Comparison and write boundary |
| --- | --- | --- |
| Application configuration | Entra application object ID and app ID in the selected tenant. Verify any recorded site binding independently. | Preserve the recorded redirect URIs, identifier URIs, group membership claims and token issuance flags. Compare the full provider property or nested object that the selected PATCH can replace, including sibling fields. Unrecorded or redacted values within that write boundary block restoration. |
| Tenant-wide delegated grant | Grant ID, client service principal object ID, resource service principal object ID, `AllPrincipals` consent type, and explicit null `principalId`. Verify both service principals. | Graph updates replace the complete space-delimited scope value. Compare a complete, unambiguous scope snapshot. Use exact grant readback and a complete tuple inventory to detect duplicates or replacement IDs. Preserve principal-specific grants and unrelated scopes. |
| App Service authentication | Full site or slot resource ID and its exact `authsettingsV2` resource. Verify the Entra provider binding and protected group references. | Treat the full replacement body as the write boundary unless the provider proves a narrower operation. A secret-free read may omit fields required to reproduce that body. Any such omission blocks restoration. |

Record typed before and acknowledged after values from the original operation.
Distinguish missing, null, empty, false, and redacted values. Reject duplicate
or malformed entries. Preserve ordered values where order has meaning. Use set
comparison only for fields with documented set semantics. Compare opaque
provider IDs and the named environment ordinally. Apply provider-specific
canonicalization only where the service contract justifies it. Store only
allowlisted non-secret evidence and digests. If safe evidence cannot represent
the entire write boundary, preserve the object and stop.

Exact reads must return the expected identity and complete fields. A filtered
list by `clientId` helps discover grant ambiguity, but Graph documents
replication delays. Require all pages and block on disagreement with exact-ID
readback. A missing target is not proof that a mutation was restored. Failure,
incomplete pagination, replacement identity and stale observations leave the
record unresolved. [Graph grant listing][graph-grant-list]

## Admission and concurrent changes

Use the following outcomes for each mutation with a verified, complete
snapshot.

| Observation | Outcome |
| --- | --- |
| Current state equals the recorded beforestate | Report no write needed. Record it as an observation without claiming this deployment restored the state. |
| Current state equals the acknowledged afterstate and the provider write boundary is complete | Prepare a review candidate. |
| Current state differs from both, or any protected identity, ambiguity or missing evidence is found | Report the conflict or unresolved evidence and preserve the object. |

A future writer must bind one approval to the exact action, operator, provider
target, generation, journal and plan digests, reviewed protection set and a
finite expiry. Under local exclusion for the exact provider target and journal,
revalidate the approval and reread the provider state immediately before the
write. Use a provider-enforced precondition that protects the full write
boundary. The version observed when reviewing the afterstate must cover changes
through submission. A stale or changed version requires a new review, even
when a reread shows the same values. The local lock covers cooperating callers
only. A manual change freeze, read-then-write, post-write comparison, and
successful HTTP response do not replace a provider-enforced precondition.

The reviewed public contracts for Graph application PATCH, delegated grant
PATCH, and the App Service auth settings PUT specify no conditional-write
guarantee for these operations. Graph grant PATCH replaces the supplied scope
set, and the App Service API is a PUT over the auth configuration. These
operations remain blocked for shared restoration. Qualify the exact route,
API version, resource shape, version source, and current-versus-stale
request behavior before considering enablement. A returned ETag alone does
not prove that a later mutation enforces it.
[Graph application update][graph-app] · [Graph grant update][graph-grant] ·
[App Service 2023-12-01 API specification][app-service-api]

On 2026-12-21, a disposable Linux Free App Service app in West US 3
exercised the App Service `2025-05-01` route with public access, the EasyAuth
platform, and its identity providers disabled. The unconditional controls
returned HTTP 200 and read back the synthetic changes. The exact
`GET /config/authsettingsV2/list` response supplied no ETag. A
`PUT /config/authsettingsV2` carrying a deliberately nonmatching
`If-Match` returned HTTP 200 and the next read showed the submitted
change. This route and shape remain unqualified for automatic restoration.
The failed precondition experiment was not replayed. It did not exercise
the slot route or any Graph write.
[App Service 2025-05-01 auth settings update][app-service-update]

The documented [web configuration PATCH][app-service-config-patch] updates
the separate `/config/web` resource. The
[Auth V2 read without secrets][app-service-read-safe] is suitable for
conflict observations, but it is a read and cannot establish the complete
write boundary. The newer [site update][app-service-new-update] and
[slot update][app-service-slot-update] still document a PUT over their own
auth settings resource without a documented conditional-write contract.
Changing API versions or targeting a different slot does not extend this
qualification. Graph's delegated grant PATCH replaces the complete scope
string and has no documented compare-and-swap protection for that field.
Conflict handling therefore preserves the target and the original receipts.
A reread may record observed beforestate, afterstate, or drift, but cannot
approve a subsequent overwrite.

Limit an approved future update to reversing the recorded mutation. A grant
that would require deletion, recreation, or an empty-scope update with
unproven semantics needs a separate design. Never delete an adopted parent,
remove the protected setup client or group, or grant consent to the setup
client. This contract grants no additional roles or permissions.

## Durable intent, generations and retry

Retain immutable before/after receipts with explicit links between
generations. The same provider target or a conflicting identity tuple can
have at most one active restoration intent. Repeated material setup updates
require explicit reconciliation of all predecessor records. Each transition
needs exact identity, a verified provider acknowledgment and a contiguous
before/after chain. Order, timestamps, equal display names and matching
final values alone cannot establish a chain. Divergence or an unresolved
predecessor keeps the target blocked. Restore one explicitly reviewed
transition at a time and preserve all predecessor evidence.

Durably record Pending before any approved write. Classify a rejected
precondition as a conflict and consume the old approval. After cancellation
following submission, timeout, lost acknowledgment, or failed checkpoint,
preserve Pending and start a read-only reconciliation. Require the exact
provider response and authoritative readback before recording that this
deployment restored the observed values. If the target already matches
beforestate after an uncertain write, record that observation separately.
If it still matches afterstate, require a new review and explicit approval
before any further submission. A completed or unresolved operation cannot
automatically replay a write. Different providers remain independent
operations, with partial completion visible to the caller and remaining
uncovered mutations visible to down.

The local checkpoint helper in `tooling/Maester-SharedRestorationCheckpoint.psm1`
exercises this retry boundary against synthetic observations. Use an existing,
trusted private directory. A canonical target digest identifies one checkpoint
file in that directory. Exclusive creation and a durable flush preserve the
original pending intent with its operation ID, journal, plan, approval, version,
beforestate and afterstate digests, and approval expiry. A second initializer
cannot replace the file. Reopening takes exclusive access and checks the exact
binding and observation order before appending.

Readback appends an observation and preserves the pending record. Matching
beforestate remains an observation without attributed success. Matching
afterstate requires fresh review. Unknown state, absence, unrelated edits, and
incomplete file records cannot authorize a retry. The helper never calls a
provider or emits a mutation or retry permission. It has no production caller.
A future executor will still need compatible generation links, one-time approval
enforcement, and evidence that the target provider enforces its precondition.

## Acceptance before enablement

Exercise actual setup and cleanup callers against inert transports. Include
reused objects, missing beforestate, no-op reruns, cross-tenant inputs, changed
app/site relationships, partial responses, duplicate or substituted grant IDs,
stale approval and an unrelated edit between the final read and the write.
Verify that an absent or ignored provider precondition leaves the object
untouched by the executor. Test competing writers, repeated material
updates, cancellation before and after submission, lost acknowledgments and
checkpoint failures. Confirm unrelated fields, per-user grants and protected
identities are preserved, no mutating request follows an unresolved outcome,
and a rerun retains the original evidence.

Require independent review before implementing a writer. Native qualification
requires a separately approved disposable target, exact provider operation,
operator, reviewed source and before/after inventories. Show that a stale
precondition rejects with no mutation and a current precondition reverses
only the recorded change. Retain the conflict, success and repeat receipts.
Keep #136 open and keep shared restoration blocked until those gates pass.

[graph-app]: https://learn.microsoft.com/en-us/graph/api/application-update?view=graph-rest-1.0
[graph-grant]: https://learn.microsoft.com/en-us/graph/api/oauth2permissiongrant-update?view=graph-rest-1.0
[graph-grant-list]: https://learn.microsoft.com/en-us/graph/api/oauth2permissiongrant-list?view=graph-rest-1.0
[app-service-api]: https://github.com/Azure/azure-rest-api-specs/blob/2caaf9e30d35dabfd6f24016b6ebe604f703287c/specification/web/resource-manager/Microsoft.Web/AppService/stable/2023-12-01/WebApps.json
[app-service-update]: https://learn.microsoft.com/en-us/rest/api/appservice/web-apps/update-auth-settings-v-2?view=rest-appservice-2025-05-01
[app-service-config-patch]: https://learn.microsoft.com/en-us/rest/api/appservice/web-apps/update-configuration?view=rest-appservice-2025-05-01
[app-service-read-safe]: https://learn.microsoft.com/en-us/rest/api/appservice/web-apps/get-auth-settings-v-2-without-secrets?view=rest-appservice-2026-07-15
[app-service-new-update]: https://learn.microsoft.com/en-us/rest/api/appservice/web-apps/update-auth-settings-v-2?view=rest-appservice-2026-08-01
[app-service-slot-update]: https://learn.microsoft.com/en-us/rest/api/appservice/web-apps/update-auth-settings-v-2-slot?view=rest-appservice-2026-03-15
