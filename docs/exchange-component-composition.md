# Exchange component composition review

The Exchange allow-list solution owns its host selection, trace collection,
state, publisher, and lifecycle wrappers. Use the existing portfolio permission
inventory to review a candidate deployment. Compare the requirements for the
selected features and roles, including resources, permission kinds, and scopes.
The comparison reads local manifests and their evidence files.

From Reference, with both consumer repositories checked out under the same
portfolio root, compare runtime declarations for Advanced Auditing and
Exchange. Add explicit `-Feature solution-id:feature-id` selections when
reviewing optional sources or hosts.

```powershell
./tooling/Get-AzdPermissionComparison.ps1 -PortfolioRoot <portfolio-directory> `
  -BaseSolution azd-advanced-auditing `
  -AdditionalSolution azd-exchange-allow-list -Phase runtime -AsJson
```

Review the `inventory`, `comparisonComplete`, and per-permission `uses` fields.
Exchange's manifest declares partial coverage. Missing manifests or changed
evidence also make comparisons incomplete. Matching declared permissions and
logical scopes do not establish that deployed identities use the same resource
or that current assignments are sufficient.

## Host boundary

The [canonical host contract](security-automation-host-runtime.md) supports
optional names and worker settings with historical defaults. A custom-name
consumer must bind exact publication, schedule pause and readback, teardown,
and rollback to its selected resources. In incremental mode, omitting the
schedule does not pause a retained schedule. The Function wrapper requires the
`SecurityReview` timer entry point. Logic App invokes an Automation runbook
and retains an Automation-account-scoped Job Operator assignment. The host
processing identity also retains its scoped evidence-container Reader grant.
Names alone do not isolate shared identities, permissions, processes, or data.

An existing-host compatibility review needs the exact account and identity,
runtime and installed modules, runbooks and schedules, job contention, network
access, ownership, retention, and effective assignments. Incomplete visibility
leaves compatibility unresolved. The comparison does not enroll Exchange in
component updates, approve live reads, or authorize existing-host adoption.

## Acceptance evidence

The [canonical component tracker](https://github.com/nathanmcnulty/azd-reference/issues/100)
records exact disposable fixture results. The [bounded direct Foundry route](https://github.com/nathanmcnulty/azd-reference/issues/126#issuecomment-7929157836)
was qualified separately from the unresolved project Responses route. Exchange
host and worker adoption, effective permissions, mail flow, pause, teardown,
and recovery are tracked in the [Exchange acceptance issue](https://github.com/nathanmcnulty/azd-work-in-progress/issues/54).
