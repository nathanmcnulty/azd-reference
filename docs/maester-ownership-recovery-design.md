# Maester ownership recovery and lifecycle reset

This design addresses [Reference #135](https://github.com/nathanmcnulty/azd-reference/issues/135).
The starting point is the dedicated resource-group lifecycle in
[#164](https://github.com/nathanmcnulty/azd-reference/pull/164) and the exact
environment identity checks in [#180](https://github.com/nathanmcnulty/azd-reference/pull/180).
Implementation requires an agreed immutable lifecycle revision and compatible
host callers. The recovery and reset paths below are proposals.

## Evidence and identity

Bind the review to the original cloud, tenant, subscription, azd environment,
solution, exact ARM resource-group ID, and recorded ownership ID. Use ordinal
comparison for the named azd environment. Compare ARM IDs under the provider's
case rules and verify each ID within the bound scope. Keep the source revision,
infrastructure source digest, and relevant receipt digests in the review.
A change to an existing receipt's bound target is a conflict.

Preserve the original infrastructure ownership receipt and setup journal
before recording recovery evidence. Retain partial IDs, response status,
operation correlation, and checkpoint failures as observations. Names, tags,
deployment output, Activity Log events, and later reads may locate an object.
Creation proof requires evidence of the original exact operation and response.
An unverified response or a durable Pending receipt leaves ownership unresolved.

Read the selected ARM subscription freshly and verify the exact tenant,
subscription, and Enabled state. Use explicit selectors for subsequent
provider reads. Read exact objects and complete scoped inventories for
ownership, dependency, and absence decisions, including required pagination.
An exact, documented provider not-found result can establish absence for
that check. Authentication and authorization failures, timeouts, redirection,
incomplete results, and unknown responses leave the decision unresolved.

Keep the original administrator setup client and access group external and
protected. If recovery uses another verified setup client, protect both
identities independently. Keep reused and shared objects and their unrelated
assignments out of owned cleanup. Shared-state restoration is tracked separately
under [Reference #136](https://github.com/nathanmcnulty/azd-reference/issues/136).

## Recovery decisions

| Starting state | Review outcome | Evidence required before any later action |
| --- | --- | --- |
| Legacy or reused resource group, or a lost receipt | Record an unowned target and preserve it. Offer read-only inventory or a separate dedicated deployment. | A separately approved adoption mode would need exact object IDs, explicit administrative authority for those IDs, and a reviewed inventory of what stays shared. Record explicit adoption separately from created ownership. The group, setup client, and unrelated children stay outside automatic down. |
| Pending create, lost or malformed response, or a known partial ID | Keep Pending and record current observations independently. A fresh absence result may inform the review while the write outcome remains uncertain. | Verify the exact original operation and its matching create response before classifying the group as created. Without that proof, keep the original intent unresolved. An operator may request an independently approved action against an exact object. Any removal, adoption, or replay requires its own review and authority. |
| Proven created group with interrupted provisioning or incomplete inventory | Preserve the creation receipt and old inventory. Keep later discoveries unclassified until reconciled. | Verify the same group incarnation and source hash. Obtain a complete exact inventory and reconcile each object to reviewed infrastructure declarations and recorded setup outcomes under the lifecycle lock. Unknown or unrelated resources, locks, or setup records block a removal plan. |
| Completed down followed by reprovision of the same named environment | Review a successor generation while retaining the terminal predecessor. | Verify that the exact old group and owned external objects are absent, no pending write or unresolved shared mutation remains, and preserved objects still match the expected boundary. Recheck the selected environment and get explicit approval for the successor. The next up must prove exact group absence and retain the exact create response for that incarnation. A create-or-update response other than the expected 201 does not establish created ownership. |

For an exact `Created` receipt, `Get-MaesterRecoveryReview -ObserveArm
-IncludeInterruptedInventory` reads the group and both exact inventory lists,
then rereads the group and checks the original ownership marker again. A
complete result can contain up to 256 unclassified resource and lock IDs in
total. Keep the observations private. A failed, canceled, incomplete, or
over-limit read yields no inventory. The result stays `Blocked` with
`IncompleteInventory`. Pending and missing receipts cannot enter this branch,
and the review creates no approval hash, ownership checkpoint, or removal plan.

## Review and approval contract

A review accepts immutable receipt snapshots, exact identities, and captured
provider observations. Return a bounded decision per target with a reason,
evidence digest, and an explicit status such as blocked, no write needed, or
action approval required. The review operates offline and carries no write
authority. Keep raw provider values and operational identities in protected
evidence. Never include credentials in a review result or receipt.

A future executor must bind each approval to one action, exact targets, the
selected operator and tenant, predecessor and plan digests, and a finite
approval window. Re-read authoritative provider state immediately before the
approved action. Reject changes to identity, incarnation, inventory, source, or
approval. If the provider cannot enforce the necessary conditional mutation
for a shared or concurrently editable target, keep that action blocked.
Approvals for reset, unlock, removal, and adoption are independent.

Write a Pending action record under the lifecycle lock before an approved
write. Preserve it if the process exits, the response is lost, or checkpoint
persistence fails. Reconciliation after an unknown write begins with read-only
verification. Cancellation before admission leaves provider state unchanged.
Cancellation after submission preserves the durable intent.

For reset, create a successor record with a new generation ID and immutable
references to the predecessor's terminal receipts. Switch the active generation
only after preserving and verifying the predecessor while both infrastructure
and setup-journal writers are excluded. Use a common exclusion mechanism or a
lock order shared by setup, cleanup, and reset. Test that a competing writer
cannot enter during the switch and that concurrent operations do not deadlock.
A repeat with the same approved plan can read
back the existing successor without issuing another create. A stale approval,
competing successor, or interrupted pointer update requires reconciliation.
Old evidence stays in the validation path. The storage layout and migration
need implementation review.

## Acceptance evidence

The initial lifecycle draft has negative tests for pending create responses,
lost checkpoints, wrong returned IDs, mismatched source hashes, unrecorded
children, stale approvals, provider timeouts, cancellation, and repeat cleanup.
Those tests cover rejection on existing paths. Recovery and same-environment
reset need their own tests.

Before enabling either path, test the actual entrypoint with forged or missing
receipts, partial IDs, uncertain outcomes, incomplete inventory pages,
cross-tenant retargeting, protected identities, stale approvals, and competing
generations. Exercise cancellation and restart before and after every durable
checkpoint and action boundary. Confirm review runs without provider mutation,
uncertain writes are preserved without replay, repeat review is idempotent,
and predecessor receipts remain byte-identical after a reset. Run the suite
with PowerShell 7.6+ and Pester 6.2.0 and independently review both rejection
cases and successful controls.

Native qualification needs an explicitly approved disposable target, operator,
immutable artifact, action, and cleanup owner. Capture before and after
authoritative inventories and retain failed and canceled attempts. The result
must show the supported recovery path, preserved shared resources and setup
client, and retained evidence through repetition. Record any manual lab cleanup
separately from the qualification result. Reference #135 remains open until
the required evidence exists.

## Offline infrastructure triage (hooks 4.1.0)

Import the infrastructure ownership module and pass a protected UTF-8 snapshot
without a BOM to the review command. Supply the original binding and evidence
independently of the snapshot being reviewed.

```powershell
Get-MaesterRecoveryReview -Snapshot ([IO.File]::ReadAllBytes($snapshotPath)) `
  -TenantId $tenant -SubscriptionId $subscription -EnvironmentName $environment `
  -SolutionName $solution -ResourceGroupName $group -OwnershipId $originalId `
  -SourceHash $originalInfrastructureHash
```

Use a null snapshot for a missing receipt. Retain the original bytes separately.
The SHA-256 identifies those bytes only. A valid structure cannot authenticate
a receipt. Every result blocks writes, including Ready, which cannot establish
terminal down. Stop on errors. Cancellation requires no rollback and the same
snapshot can be reviewed again. By default this step does not read provider state or the
setup journal, switch generations, approve actions, or enable adoption.

### Pending create observations (hooks 4.4.8)

If the original receipt has a protected `.create-observation` companion,
pass its original bytes as `-CreateObservationSnapshot` alongside `-Snapshot`.
Omit the parameter if the companion is missing. The command reads neither
file itself. Keep the receipt, companion and journal private and unchanged.

`CreateObservation.Status` describes only that companion.

| Status | Meaning |
| --- | --- |
| Missing | No companion was supplied for Pending. The original outcome is unknown, including after cancellation, a lost response or a failed checkpoint. |
| Orphaned | A companion was supplied without a valid Pending receipt matching the original binding and evidence. |
| Malformed | The bytes exceed 4 KiB or fail strict UTF-8, unique-key JSON or writer schema checks. |
| Mismatched | The recorded SHA-256 differs from the digest of the exact Pending bytes. Reserializing the receipt can cause this. |
| Usable | Only the original HTTP status (possibly null) and exact group ID and marker match flags are returned. These unsigned observations cannot prove creation, even for a 200 response with both flags true. |

Orphaned, malformed and mismatched companions stop review before provider
access. For Pending with a missing or usable companion, `-ObserveArm` allows
one exact group GET. `GroupAbsent` requires a typed 404 for this group.
`UnclassifiedGroup` reports an exact present group with `ArmMarker` set to
`Match`, `Mismatch` or `Missing`. Inconsistent or incomplete reads return
`Unresolved`. Neither the current marker nor absence settles the earlier PUT.
The result remains `Blocked` with `UncertainCreate`. Pending cannot start
inventory, replay the write, adopt, approve cleanup or open a successor.

The review rejects partial HTTP responses, range or continuation headers,
paging members and contradictory error bodies. The original create path
also refuses incomplete or contradictory 201 evidence. Only the original
create path can checkpoint creation. The interrupted inventory option still
requires a proven Created receipt and a final group recheck.

### Separate journal and provider review

For a separate journal check, import the ownership journal module and call
`Get-MaesterJournalRecoveryReview -Snapshot $journalBytes -Binding $originalBinding`.
Use the full original setup binding, including the protected setup client and
any optional fields, for the same target. Conflicts, uncertain writes and active
operations remain blocked. An empty or deleted-only journal still requires
external verification. Keep both original snapshots and digests together.

For public Azure, adding `-ObserveArm` to the infrastructure review requests a
fresh subscription check and read-only group observation. A matching Ready
group also gets resource and lock list comparisons. A paginated response
remains unresolved. ListedIdsMatch describes listed IDs only. GroupAbsent
requires the exact ResourceGroupNotFound response and never resolves a pending
create. Neither observation establishes incarnation, external object absence,
or reset eligibility. No Graph or repository calls are made.

`Get-MaesterExternalRecoveryReview` takes the named project's existing setup
journal and reads it under its lifecycle lock. It can compare recorded Entra
application, service principal, and Azure DevOps repository identities and
their dependencies using the existing exact-target checks. It uses the
current authorized session, with interactive login and session replacement
disabled. Pending and conflicting operations remain in the original journal.
The report binds the journal bytes by SHA-256 and reports the digest, kind, journal state, and observation of each reviewed
record, with a count of unreviewed records. An Azure DevOps repository HTTP 404 can
reflect missing repository access, so it remains unresolved. A provider
not-found observation and a
matching recorded tuple both leave the plan blocked. Shared mutations,
additional provider kinds, and generation switching require separate
verification and implementation.

### Unproven resource-group create responses

When a create returns a decoded response without exact HTTP 201 ownership
proof, the initializer attempts to save a sibling `.create-observation` file.
It records the exact Pending receipt digest, a bounded HTTP status (or null),
and whether the response matched the receipt's group ID and ownership marker.
The marker match is reported only for an exact group ID. Raw provider values
and foreign IDs are excluded. Preserve this file with its original receipt.

The observation has no recovery authority. The Pending receipt remains intact
and subsequent initialization stays blocked. An observation without its receipt
also blocks initialization. Transport failures, unparseable
responses, or an interrupted local write can leave only the Pending receipt.
A missing observation says nothing about provider state.

### Interrupted infrastructure-only generation

`Invoke-MaesterInfrastructureGenerationSwitch` offers a bounded switch for a
proven HTTP 201 create still in the `Created` state, before external setup
started. It requires the exact named target, unchanged infrastructure source,
operator object ID verified with a subscription-scoped Graph `/me` read,
a new successor UUID, and an expiry within fifteen minutes. Preview returns
the exact approval hash, bound to the project root, after an authoritative
resource-group not-found result. Submit that hash and the same inputs to commit the local switch.

The operation takes the infrastructure lock before the setup-journal lock.
An existing setup journal or another writer blocks the switch. It commits
one atomic generation checkpoint that retains the approved operator and
expiry. The old receipt stays in its original
location and is verified against the checkpoint hash whenever the new
generation is opened. A repeated call for the committed plan reads back the
same successor. A different or expired plan cannot publish a checkpoint.
The first subsequent initialization takes both locks again and rejects any
new external setup journal. It requires fresh authoritative group absence
and a new HTTP 201 create proof with the successor ID.

The initial infrastructure-only switch preserves the blocked result for
uncertain creates, lost receipts, and adoption.

### Completed-down reset and generation-aware setup

Postdown records terminal evidence for a Ready infrastructure receipt once
ARM confirms typed absence and the original source and locks reconcile.
An environment with external setup can qualify for this terminal checkpoint
when its exact generation-bound setup journal is empty. A journal containing
provider operations remains a separate external-reconciliation case, including
deleted-only journals. Previous credentials and shared objects remain protected.

Prepare the setup plan against the ownership ID returned by
`Resolve-MaesterInfrastructureBinding`. Carry that exact ID through approval
and pass it to `Register-MaesterExternalSetupStarted -ExpectedInfrastructureOwnershipId`.
Set the returned `InfrastructureOwnershipId` as `infrastructureOwnershipId`
in the journal binding. The journal routes to the current generation while
holding the shared setup lock. Writable setup opens verify any recorded
runtime resource and principal against the approved inventory and provider.
Legacy workspaces retain the original binding. Host wrappers need explicit
adoption before running setup after a switch.

Use the same reviewed switch command after terminal down. Terminal evidence
binds the retained receipt and, where present, the empty setup journal by
their original byte digests. Both lifecycle locks exclude setup writers
during the change. Each further switch records an immutable checkpoint next
to its predecessor, preserving the earlier checkpoints and the exact
successor approval. Postdown and normal initialization select the active
generation from that chain.

### Completed-down proof for scoped ARM records

For an explicit infrastructure generation, postdown can retain terminal
evidence from a nonempty journal when every record is a created ARM role
assignment or management lock, journaled as deleted with its exact provider
ID. Each target must belong to the same resource group or a resource recorded
in that generation's approved inventory. All scope and journal validation
runs before provider reads. The original journal remains intact.

While holding the two lifecycle locks, the command verifies the selected
tenant and Enabled subscription, exact group absence, and the typed
`LockNotFound`, `RoleAssignmentNotFound`, or `ResourceGroupNotFound` response
for each corresponding exact ARM read. Duplicate JSON members invalidate the
provider response or azd environment. Subscription ID and resource ID compare
ordinally with case ignored. The `Enabled` state requires an exact token.
The command records the existing receipt
and journal snapshot digests and the scoped ARM proof kind. Repeated terminal
validation, switch review and approval, and the first successor create check
the exact ARM targets again. Historical chain replay validates the retained
bytes. This allows an active successor to reuse the resource group name while
preserving the previous approved action and evidence.

Pending or conflicting operations, requests without verified visibility, and
records outside those exact ARM scopes keep reset blocked. Entra, Exchange,
Azure DevOps, adopted or shared mutations, and legacy journals still require
separate reconciliation and provider-specific proof. These checks issue only
read requests and establish no new cleanup, permission or adoption authority.
