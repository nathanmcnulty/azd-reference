# SWA report-viewer native acceptance

The offline prototype in `examples/swa-report-viewer` supports source review for
[Reference #128](https://github.com/nathanmcnulty/azd-reference/issues/128) and the
[Maester viewer design](https://github.com/nathanmcnulty/azd-maester/blob/870cbe89dc00928935e145eb33e9799361221de0/docs/report-viewer-design.md).
Native acceptance is pending. Any lab activity requires separate authorization.

## Owner decisions before native qualification

- Accept or decline the preview role source for the intended report audience.
  Approve the exact app role assignment policy and an acceptable revocation window.
- Approve one disposable Standard site in the authorized lab, its synthetic content
  and test audience, and the owner of each site, app, identity, and hostname.
- Approve the publisher trust boundary, protected credential reference, immutable
  deployer version, serialization and reconciliation contract, and rollback and
  cleanup owners. Decide whether a separately reviewed real-report adapter can
  enter qualification after the synthetic run.

## Evidence required from a separately authorized lab run

Bind each result to the immutable source commit/tree, exact target, runtime,
artifact digest and, where applicable, authoritative deployment ID. Keep identity
selectors, raw claims, and credential values private. Record pass, fail or
pending for each item and retain sanitized failure evidence.

| Gate | Required evidence |
| --- | --- |
| Site and reader identity | Standard and managed Node 22 readback, dedicated workforce federated identity and exact issuer, audience, app, and FIC settings, plus ownership and narrow grants. |
| Callback and routes | Platform callback isolation across all served hostname and environment classes, sanitized claim shape, exact report bytes for the assigned reader, and denial for anonymous, unassigned, wrong-role, and other-tenant readers across report and asset routes. Sign-in and sign-out remain usable under the route policy. |
| Revocation | Measured access lifetime for existing and fresh sessions after the disposable test assignment is revoked, checked against the owner-approved window. |
| Publisher boundary | Separation from the assessment runner, exact reviewed inputs and artifact inventory, authoritative target readback, and synthetic served bytes that match the prepared artifact. |
| Publication lifecycle | Serialized publication, stale-plan rejection, reconciliation after uncertain outcomes, and evidence that token rotation and rollback preserve the approved authorization and artifact history. |
| Report compatibility | Separate review of actual Maester HTML, scripts, styles, and assets before any real report is considered for publication. |
| Cleanup | Verified absence of owned disposable resources or restoration to the recorded baseline, with adopted and shared resources accounted for. |

Any separately authorized Azure write, including cleanup, requires the approved
lab boundary and a fresh scoped subscription check for the exact subscription,
expected tenant, and Enabled state. Source review and hosted CI leave these gates
pending.
