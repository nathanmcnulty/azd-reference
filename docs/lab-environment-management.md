# Lab environment management

`portfolio/lab-environments.example.json` is a machine-readable, reviewable
registry for lab ownership and observed Azure control-plane state. It is a
planning and reporting contract. It is not deployment input, a permissions
manifest, a secret store, or evidence that an environment is healthy.

The registry names the expected tenant, the target subscription, the
subscriptions that may be queried, and each solution's desired environment.
Each observed environment records its subscription, optional resource group,
source revision, validation status, and whether tenant objects are tracked.
`tenantObjectsTracked` is a declaration of tracking scope. It never proves
that an object exists or that a deployment works. A `tenant` row with no
resource group is reported as `tenant-only`; a non-tenant row with no resource
group is reported as `unmapped`. Neither is reported as a working resource
environment.

## Read-only status

Use fixture data for offline review and tests:

```powershell
./tooling/Get-AzdLabEnvironmentStatus.ps1 `
  -RegistryPath ./portfolio/lab-environments.example.json `
  -InventoryDirectory ./tests/fixtures/lab-environment-inventory `
  -OutputPath ./lab-environment-status.json
```

The bundled inventory contains synthetic JSON arrays. `accounts.json` maps
explicit subscription IDs (`id`) to tenant IDs (`tenantId`). Every declared
subscription must appear in that array with the expected registry tenant.
Absent or conflicting account evidence blocks inventory reads for that
subscription. This check measures agreement between local inputs.

The tool reads `groups-<subscription-id>.json` and
`resources-<subscription-id>.json` for each validated subscription. Empty arrays
are valid fixture observations. Missing or invalid files leave coverage unknown
or failed and affected resource counts null. The tool reads inventory only from
the supplied directory.

`coverage` is `complete`, `unknown`, or `failed`. Unknown and failed coverage
produce a nonzero exit status. `present` means only that the declared resource
group was returned by a successful group query. It does not certify runtime
health, endpoint behavior, identity authorization, or human-visible output.
Extra resource groups and resources are `unmapped`. Resources are counted as
tracked when their resource group maps to a declared environment; resources
in extra groups are untracked. Tag drift is reported separately for the
required ownership markers and for optional compatibility markers. If
`-OutputPath` is supplied, it must name a new file and cannot refer to the
registry; existing reports are preserved.

The required tags are:

- `solution`
- `lab-environment`
- `owner`
- `cost-center`
- `portfolio`

Existing `environment` and `managed-by` tags are retained as optional
compatibility markers and are reported separately. Registry rows can provide
`desiredTags` to set reviewed values; otherwise the tool uses the solution and
environment names, `unassigned` for owner and cost center, `azd` for
portfolio, and `azd` for the compatibility marker.

### Failed or interrupted provisioning

A resource group can be present and report `Succeeded` while a child deployment
failed or an azd process stopped before it recorded the inventory. Default
`CanNotDelete` locks can survive on the resources that did provision. Record the
process outcome, exact deployment outcome and lock observations separately.

To include those observations in the existing read-only status report, pass
`-LifecycleEvidencePath` with a private JSON array. Each version `1` entry maps
to one exact registry solution, environment, tenant and ARM resource-group ID.
Use scalar strings for identifiers, timestamps and status values. Use a
canonical hyphenated operation UUID and exact status spellings. Duplicate JSON
members and dot segments in lock IDs are rejected.
Use the operation UUID from the bound deployment receipt when one exists.
Keep the original operation output, provider deployment ID, exit code,
configuration and component-lock evidence with the private receipt. The report
uses a bounded projection of the capture, which can be formed from archived
evidence without contacting the target again.

```json
[
  {
    "version": "1",
    "tenantId": "11111111-1111-4111-8111-111111111111",
    "resourceGroupId": "/subscriptions/22222222-2222-4222-8222-222222222222/resourceGroups/rg-example-pilot",
    "solutionId": "example-solution",
    "environmentName": "pilot",
    "operationId": "44444444-4444-4444-8444-444444444444",
    "observedAtUtc": "2026-01-01T12:00:00Z",
    "sourceRevision": null,
    "provisioningStatus": "unknown",
    "processStatus": "interrupted",
    "lockInventoryStatus": "unknown",
    "locks": null
  }
]
```

Use `failed`, `canceled`, `succeeded` or `unknown` for the exact provider
operation. Use `failed`, `interrupted`, `succeeded` or `unknown` for the process.
Use a full source commit only when evidence binds it to that operation. A
matching registry revision is a correlation result and carries no payload
verification. Preserve unknown source or provider state when there is only an
interrupted client process or a group-level status.

Use `lockInventoryStatus: complete` only after a complete capture of direct
group and descendant resource locks. Supply an array of objects with the exact
lock `id` and `level` (`CanNotDelete` or `ReadOnly`). Record inherited locks and
any permissions or retention limits separately in the private teardown review.
Use `unknown` with `locks: null` for incomplete reads, including pagination or
visibility gaps. A complete empty array reports zero direct locks at capture
time. A positive lock count that conflicts with a missing group inventory is
reported as `conflicting`. Lock IDs stay out of the status report.

`ownershipReviewRequired` preserves failed or interrupted attempts for the
operator. Retain the original ownership receipt, the exact invocation and the
partial inventory. Before any proposed retry, unlock or deletion, verify the
target binding and group incarnation, classify the exact resources and locks,
and obtain the applicable action approval. Preserve shared or uncertain items.
The status report grants no authority. Use the existing
[Maester ownership recovery review](./maester-ownership-recovery-design.md)
and [shared-restoration review](./maester-shared-restoration-design.md) for
their respective scopes. A clean lifecycle additionally requires functional
evidence and authoritative terminal absence or restoration. Any remaining
protected resource needs a separate retained-operation decision with a named
accountable owner, review date and workload and cost bounds.

## Subscription operating constraints

The optional `subscriptionPolicies` array records reviewed planning
constraints per declared subscription. Each entry names the subscription,
display name, `primary` or `support` role, monthly credit, budget name and
amount, and a planning ceiling. The schema requires positive amounts; the
status tool also requires unique policy subscription IDs, requires each ID to
appear in `subscriptions`, and rejects a planning ceiling above monthly
credit. Older registries without this array remain valid.

The status report labels these values `planned-only`. They are surfaced for
budget and placement decisions and do not measure remaining credit, spending,
budget forecast, or Azure billing state. No billing API, secret, or credit
balance is read.

## Identity and resource boundaries

Each repository and environment should use its own OIDC deploy identity. The
identity is scoped to the resource group it deploys, with the repository and
environment encoded in its federated credential subject. A deployment receipt
records the exact source revision, tenant, subscription, resource group, and
identity used. A receipt is evidence about one operation; it does not replace
the registry or prove later state.

Runtime identities are separate from deployment identities and receive only
the data-plane access needed by the running workload. A GitHub App is used for
repository operations only, installed on explicitly approved repositories. It
does not receive Azure, Microsoft Graph, Actions administration, or unrelated
repository permissions.

Logs can use a shared workspace for centralized investigation. Storage,
Key Vault, and compute remain per workload so data, secrets, and runtime
failure boundaries stay isolated. Shared logging does not grant a workload
access to another workload's data or keys.

## Deployment identity plan

Generate a review-only identity plan for one exact registry row with:

```powershell
./tooling/Get-AzdLabDeploymentIdentityPlan.ps1 `
  -RegistryPath ./portfolio/lab-environments.example.json `
  -SolutionId <solution-id> `
  -EnvironmentName <azd-environment> `
  -GitHubEnvironment <github-environment> `
  -OutputPath ./lab-deployment-identity-plan.json
```

The plan requires an `azure` solution, a unique exact environment binding,
declared subscription membership, a non-null workload resource group, and a
40-hex source revision. It places a deterministic user-assigned managed
identity in `rg-azd-lab-management` in the registry target subscription and
binds the exact GitHub OIDC subject
`repo:owner/repository:environment:<github-environment>`. The plan proposes
Contributor at the workload resource-group scope and marks it ungranted;
the tooling does not call Azure or GitHub and never creates identities,
credentials, role assignments, policies, or hooks.

`OutputPath` must name a new file in an existing directory. The tool refuses
to overwrite the registry or an earlier report; use a new receipt filename
for each review.

## Review gates

Review the exact source revision and target binding independently. The example
registry leaves the revision unset. To exercise planning with synthetic input,
use `tests/fixtures/valid/lab-environments.json` and supply a synthetic 40-hex
revision in a local copy. The planner records Contributor as proposed and
ungranted and sets `grantContributor` to false in the suggested inputs.

Live tenant and subscription verification, GitHub environment and
default-branch protection, OIDC exchange, authorization review, deployment,
runtime checks, and operational receipts each require separate evidence.
Fixture coverage and a generated plan record only the offline review.
