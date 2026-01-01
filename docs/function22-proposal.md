# Proposed Function 2.2.0 setup contract

Local proposal only. This path requires both proposed components and an
explicit Function caller. It cannot create or consent a setup application.
No host or profile is opted in by a version update.

The Function worker uses six ordinary operations across report metadata,
license discovery, recommendations, authorization policy, device registration
and MDI health. The first two share Organization.Read.All for a fresh identity.
The five application IDs in Maester-Function22.json are an exact minimum for
these operations. Mail.Send is independently selected. The additional
[Organization.Read.All application ID](https://learn.microsoft.com/graph/permissions-reference#organizationreadall)
uses the application column. The other IDs match Maester-GraphPermissions.json.
A Minimal or Extended label binds the selected configuration. Neither expands
this contract. Existing broader alternatives require separate review when
they would change the narrow delta. No substitution or automatic revocation.

The operator must already have a matching tenant-owned process session.
Function review requires exactly Application.Read.All. Apply additionally
requires AppRoleAssignment.ReadWrite.All. Any unexpected reported scope
stops the operation. The Function setup-client probe validates its principal
ID, app ID and home tenant on reuse. The initial check additionally verifies
the single-tenant public application and localhost redirect. No organization
probe, interactive login, context replacement or common-scope fallback is
permitted in this mode. Independent operator authorization and applicable
directory role requirements still apply. Scope strings cannot prove those
requirements or tenant entitlements.

The caller owns deployment and ownership proof, recalculates the Function
approval digest and supplies it for inclusion in the canonical plan. Apply
requires the approved plan hash, an exact Function journal and post-write
readback by the caller. A response is not final readiness. Preserve every
uncertain outcome. Approval, native validation and release remain held.

## Local defensive revision

The caller must name FunctionReview or FunctionApply and retain the
corresponding verified session. Common is still the default for ordinary
callers. The common planner refuses either Function context. A preview
inside the apply flow uses FunctionApply to recalculate the same plan.
Only explicit apply with the current approval hash can authorize the
planned delta. The plan binds the Function contract
across both session phases. No human approval is inferred.

The first-generation binding uses functionFirstGenerationId on the original
journal path. It must agree with the reviewed ownership ID and a validated
Ready infrastructure receipt. Setup registration checks that same ID under
the infrastructure lock. An infrastructureOwnershipId still denotes a
switched generation and cannot substitute for this marker. Older journals
are never upgraded automatically.

The coordinated transport rejects raw Function writes. For each assignment
it validates plan integrity, the exact target, selected role tuple and
locked journal, checks the started receipt again and constructs the body
from the validated tuple. It creates the pending record itself before
sending. An unresolved result still requires manual reconciliation.
These checks assume trusted source and a trusted local filesystem. They
do not provide a signature, tenant authorization or lifecycle readiness.
