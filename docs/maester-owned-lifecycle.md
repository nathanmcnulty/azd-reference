# Maester ownership-aware lifecycle

Hooks **4.0.3** retains the reviewed 2.1.0 Process-scoped consent contract, exact federated target checks and lossless credential timestamps. This is a breaking cleanup migration. Automatic cleanup requires exact ownership receipts. The four standalone consumers need a separate adoption that updates their preup, preprovision, setup, predown and postdown callers along with the canonical files and component locks.

## What `azd down` owns

The supported initial round trip uses a **fresh, dedicated resource group**, no sharing and no concurrent provisioning from other processes or machines. A preprovision hook records intent before creating an absent selected group, accepts ownership only from the exact ARM **201 Created** response, and checkpoints it immediately. A 200 response, timeout, malformed response or failed checkpoint is not ownership proof. Existing groups are never silently adopted.

Postprovision binds the exact resource and lock IDs declared by the reviewed Bicep source before optional access setup starts. Repeated same-source completion retains the proven inventory and prior lock history. ARM-listed foreign resources and unowned locks block down. The ownership marker rejects a different group incarnation; the marker/tag alone does not prove creation.

Deleting the dedicated group deletes its accounts, child resources and contents, including stored reports, packages and other data. ARM's resource-group listing does **not** enumerate every provider child or data-plane item. Do not share these accounts or add unrelated workloads. The code does not claim an exhaustive provider-content inventory or a distributed transaction.

## Durable external ownership

The selected environment retains two local, ignored files under `.azure/<environment>/`:

- `maester-infrastructure-ownership.json`: exact infrastructure creation proof, reviewed source/inventory, lock checkpoints and whether external setup started.
- `maester-setup-ownership.json`: exact tenant/subscription/environment/solution bindings, protected setup-client identity and per-operation external ownership.

Keep these files for the full deployment lifecycle and recovery. They contain nonsecret identity/operation metadata, not tokens or credentials. Unsigned local files cannot prove authenticity against an attacker able to rewrite them; cleanup independently verifies live provider IDs, complete tuples and dependencies.

Setup holds one local lifecycle lock before fresh target revalidation and throughout its writes. Each write records pending intent first, then persists exact response IDs before another remote operation or readback. No-op setup retains earlier ownership. Unknown outcomes remain pending and block replay; matching names or later discovery cannot convert them into creation evidence. A missing external journal after the infrastructure marker says setup started blocks down.

New grants and federated credentials on an adopted parent have their own ownership. Deployment-owned external identities and objects must stay dedicated for their entire lifetime; do not repurpose, share or concurrently edit them. Configuration/dependency checks cover the reviewed fields (including web redirects, identifier URIs and sign-in audience), not every possible application property or downstream reference. They are not a guarantee that arbitrary later reuse will be discovered. Reusing an application, service connection, pipeline or repository does not make that parent deployment-owned. Shared changes requiring concurrency-safe restoration remain explicit unresolved records until a supported recovery flow exists. A later material update to an already recorded shared mutation/publication can require reconciliation; the journal does not silently rewrite earlier before/after history.

### Azure DevOps shared mutation inventories

The ownership journal accepts optional complete before and after inventories
for `AdoServiceConnectionBinding` and `AdoPipelineAuthorization`. Use them
only with an immutable binding containing `adoOrganizationUrl`,
`organizationId`, and `adoProjectId` or `projectId`. Validate the exact
organization, project, and endpoint ID or permission resource type and ID on
the provider read. An inventory represents the entire response for that
resource. If the read is filtered, partial, or indeterminate, stop before
preparing a complete receipt.

- Endpoint binding snapshots include `appId`, `scope`, `issuer`, `subject`,
  the Boolean flags `isDraft`, `isReady`, and `isShared`, and the
  `projectReferences` array. Each reference includes the exact `projectId`
  and `projectNameSha256`, `nameSha256`, and `descriptionSha256` for the
  provider fields `projectReference.name`, `name`, and `description`,
  respectively. Hash the exact UTF-8 text as lowercase SHA256 hex, including
  empty strings. Record provider null or absent text as explicit null. The
  journal stores comparison digests for free text. Both snapshots must
  include the target project reference, and the after snapshot must match
  the expected application ID.
- Permission snapshots include Boolean `allPipelinesAuthorized` and the
  full `pipelinePermissions` array. Each row includes the positive
  decimal string `pipelineId` and the Boolean `authorized`. Include
  denied rows and preserve an explicitly empty inventory as an empty array.
  Optional legacy `pipelineIds` must exactly match the authorized subset.

Each inventory accepts up to 256 unique identities. Write pending intent
with the complete planned after snapshot before any remote mutation. After
an acknowledged mutation, pass the complete observed after snapshot
explicitly to `Complete-MaesterOwnedOperation`. Array order does not affect
the comparison. An absent, partial, or different observation leaves the
receipt pending. Legacy receipts remain readable with their original
evidence. These inventories support drift review. Automatic restoration
remains disabled pending provider qualification of conditional writes and
any required replay data.

## Owned repository publication updates

Hooks 3.1.0 supports one narrow successor contract for a branch in a receipted,
deployment-owned Azure DevOps repository. Each new publication explicitly names
its terminal applied predecessor, binds the previous commit to that receipt, and
records the planned new commit before the remote push. Earlier receipts remain
immutable. A no-op retains the existing receipt; an unknown push outcome remains
pending and blocks further setup. Shared/adopted repositories and other mutation
types do not receive this successor behavior.

The chain must keep the same organization, project, repository, branch and owned
parent, with no forks, cycles, missing predecessors or rewritten commits. Cleanup
accepts only the terminal recorded commit for each live owned branch, so a rollback
to an older recorded commit or unrelated source change still blocks deletion.
This lets a host separately approve unrun pipeline preparation, exact-pipeline
authorization and later chosen schedule/file updates without losing teardown
evidence. It does not activate schedules or authorize runs by itself.

## Azure DevOps ownership adoption

Record an `AdoPipeline` creation intent in the bound setup journal before creating
the definition. Complete it only from the acknowledged create response with
its exact definition ID and revision, and bind the intent to the organization,
project, repository, branch and case-sensitive YAML path. Reuse of a definition
does not establish ownership. Leave existing adopted definitions outside the
owned pipeline ledger. Predown reads owned definitions by ID and stops before
Azure unlock if the definition is missing, inaccessible or fails the tuple
check. Postdown rechecks the tuple at its own approved deletion boundary.

The 4.x entrypoint requires both ownership receipts and synchronized lifecycle
callers. The 1.x `AZDO_PIPELINE_*` environment fields are insufficient to
migrate an existing definition into this ledger.

### Resume an interrupted Azure DevOps PostDown

Postdown rechecks the exact definition before recording `deleting` and sending
DELETE. It persists the provider's HTTP 200 or 204 on the same operation under
the journal lock before checking for absence. A fresh exact GET returning HTTP
404 after that checkpoint completes the deletion receipt. If absence verification
or a later cleanup step fails, use the direct `Invoke-MaesterDown.ps1 -Phase
PostDown` retry printed by the hook and approve the new plan. The retry skips a
second DELETE and continues once it verifies the acknowledged definition absent.
An acknowledged definition that is still visible stays unresolved.

A first HTTP 404, a DELETE returning HTTP 404, a lost response or a lost
acknowledgement checkpoint leaves that exact operation unresolved. This also
applies to an older `deleting` pipeline receipt without a checkpoint. Preserve
the journal and the command output. Have an Azure DevOps operator authorized to
read the bound project confirm the organization, project, exact definition ID
and, if the definition is visible, its repository, YAML path, branch and revision.
Collect any provider request IDs or independently retained evidence for the
original DELETE. Use the [read-only recovery review](maester-ownership-recovery-design.md)
to document the blocked lifecycle and take the exact evidence to the solution
owner for reconciliation. A generic not-found response or a name match is
insufficient. Leave the operation blocked while evidence is incomplete.

## Hook order and approval

1. **Predown** checks receipts, fresh ARM context, journal-owned Azure DevOps pipeline definitions, service connections and repositories and the dedicated group inventory. It previews external effects but does not delete apps, grants or Azure DevOps objects.
2. If deployment-owned delete locks exist, a **separate default-No confirmation or exact current unlock-plan hash** authorizes only those IDs. Foreign locks block. If azd's later infrastructure prompt is canceled, these explicitly approved locks remain removed; Azure resources and external authorization remain unchanged.
3. **Azd** presents its normal infrastructure-deletion confirmation. A generic `--force` is not approval of the hook's unlock or external-cleanup plans.
4. **Postdown** proves the exact bound resource group/runtime absent, loads the latest journal under its lifetime lock, and creates a fresh external cleanup plan. Directly invoking postdown while Azure remains is rejected.
5. External cleanup requires a fresh default-No confirmation or exact plan hash. Each owned child/assignment is verified, checkpointed as deleting, removed by exact ID and checked for absence before a terminal receipt. Only authoritative not-found counts; permission failures, timeouts, tuple changes, foreign dependencies and still-visible objects fail.

The postdown PowerShell process needs its own selected setup session. The exact delegated scope union is printed before any optional normal-browser login. Those scopes must already have separately approved administrator consent; stop on new consent or unexpected device-code prompts. The Process-context SDK shared authentication-record caveat from the consent documentation still applies. There is no Azure CLI Graph-token fallback and no runtime permission to grant itself access.

Hooks **3.1.1** rejects the interactive down-hook path before owned-lock removal when outstanding cleanup records remain but CI, inherited `AZD_NON_INTERACTIVE=true`, or redirected stdin prevents its prompts. Read-only predown plans, terminal journals and deployments without external setup retain their existing behavior. This is a guard on the requested interactive workflow, not a ban on direct noninteractive cleanup: an explicitly selected, verified Process session and fresh exact cleanup hash remain supported in the same PowerShell process. A session in the shell that launches `azd` does not transfer to its hook subprocess.

Use an interactive terminal for the normal `azd down` flow and omit `--no-prompt`. YAML `interactive: true` attaches a hook to the available input; it does not create a terminal. In the inspected [azd 1.23.0 hook runner](https://github.com/Azure/azure-dev/blob/9a02add5930c2c87b6b2c78443e4d8132587417d/cli/azd/pkg/ext/hooks_runner.go) and [1.29.0 hook runner](https://github.com/Azure/azure-dev/blob/fc06de978b9e9dc98a50ebb601a18b0f9f24071a/cli/azd/pkg/ext/hooks_runner.go), `--no-prompt` is not exported as a shell-hook environment flag. `AZD_NON_INTERACTIVE` is a CLI input, and `AZD_NO_PROMPT` propagation belongs to extension subprocesses. The guard checks actual prompt availability rather than assuming such a flag exists. A later login or cleanup cancellation can still leave Azure removed and external cleanup incomplete; the early check cannot guarantee later browser sign-in or user approval.

If Azure deletion succeeds but external cleanup fails or is declined, the hook returns failure and retains its receipts. The error provides the canonical sibling `Invoke-MaesterDown.ps1` entrypoint with `-Phase PostDown` and the original project/environment/solution/tenant/subscription anchors. Run it in an interactive terminal with `-InteractiveConsent` to select fresh normal-browser sign-in if needed, then review and separately approve the fresh cleanup plan. Calling the cleanup module directly with only `-InteractiveConsent` does not select login.

The four standalone consumers also expose `scripts/Run-AzdPostDown.ps1`. For a read-only recovery preview, run `./scripts/Run-AzdPostDown.ps1 -EnvironmentName <original-environment> -TenantId <original-tenant> -SubscriptionId <original-subscription> -PlanOnly -AllowInteractiveGraphLogin`. To review and approve cleanup interactively, use the same original anchors with `-InteractiveConsent`. The Automation baseline containing managed-identity app-role receipts selects the existing `Application.Read.All`, `Directory.Read.All`, and `AppRoleAssignment.ReadWrite.All` cleanup union; other journal kinds select their existing additional scopes. Each separate PowerShell process needs its own verified session. Rechecking exact Azure and provider absence is mandatory on every retry; ARM managed-identity deletion alone does not discharge Graph receipts.

PostDown requires a typed `ResourceGroupNotFound` response from the exact
resource-group GET. If a runtime is recorded, its exact GET must return
`ResourceNotFound` or `ResourceGroupNotFound` for the same bound group.
A response that supplies a target must match the exact requested resource or
its proven missing group. Status-only and ambiguous responses keep external
cleanup blocked.

## Preserved and separately managed prerequisites

The administrator-created public setup client, its service principal/consent, and the selected access group are external prerequisites. This deployment does not create or own that client, and `azd down` does not delete it. A temporary validation bootstrap needs its own exact ownership receipt and separately approved cleanup using an independent administrator identity; never self-delete the client while using it.

Legacy/reused groups, old configuration-only grant lists, uncertain or malformed create responses and unsupported shared-object rollback require explicit recovery. A partial malformed response remains pending even when one identity fragment is known. Completed down retains its receipts; same-environment reprovision is intentionally blocked until a reviewed reset/recovery flow exists. Use a fresh named environment for the supported initial round trip. Their presence is reported as a blocker, never hidden by manual cleanup or a successful exit. Deleting an owned Azure DevOps build definition also deletes its associated builds, history and artifacts; that consequence is included in the exact cleanup plan. The provider does not support a revision-conditional DELETE, so a fresh revision read is a guard rather than an atomic concurrency guarantee. Reused ADO repository publication/history and shared endpoint-wide authorization need preservation-safe, independently reviewed restoration rather than repository deletion or branch reset.

## Qualification boundary

Offline tests must exercise real setup and actual predown/postdown entrypoints with provider-boundary fixtures, covering cancellation, no-op repeats, partial writes, missing receipts, stale approval, wrong bindings, protected identities, foreign dependencies, typed absence and safe retries. Static source assertions alone are insufficient.

Native acceptance remains separately approved: capture before inventories, run actual `azd up` and `azd down`, test cancellation/unlock semantics, then verify owned Azure/Graph/Exchange/ADO objects absent and preserved prerequisites present. No manual deletion may mask a lifecycle failure. Source tests, review and hosted CI do not establish that live result.

Native qualification requires a synchronized consumer, a fresh dedicated resource group, an interactive azd terminal, the separately provisioned setup client and administrator account with preconsented scopes, and access to the selected ARM tenant and subscription. Exchange and Azure DevOps cases also require their respective scoped operator access and exact target bindings. Capture the separate before and after inventories for the administrator client, its consent, the selected access group and reused objects.


## Hooks 4.0 preflight migration

Update preup wrappers to pass `-ProjectRoot (Split-Path $PSScriptRoot -Parent)`,
`-EnvironmentName $env:AZURE_ENV_NAME`, and the exact `-SolutionName` to
`Invoke-MaesterPreUp`. Pass the same three selectors to
`Invoke-MaesterPreProvision`; keep any host Git/ADOPS prerequisite switches on
both wrappers. Remove the consumer's later duplicate infrastructure initializer.
Synchronize canonical files and the component lock together; never patch vendors.

Hooks 4.0.4 let a host supply `-BeforeOwnership` to either entrypoint. It receives
the selected project root, environment, solution, subscription, tenant, resource
group, and location after wizard revalidation. A host can read its provider
inventory there and throw on incompatibility before receipt creation. Any
earlier host guard can still run before the wizard. The shared initializer
rereads the bound target before opening a receipt. Use `-PassThru` when the host
needs the ownership result for later metadata; the default emits no ownership
result.

The native azd up lifecycle initializes Bicep before its provision workflow, and
resource-group-scoped initialization can create the group. Preup must therefore
complete prerequisite checks and receipt-backed creation first. Direct azd provision
runs the project preprovision hook before its provider initialization (layer hooks
are not equivalent). Preprovision validates saved configuration without prompting
again. To collect new choices, run the preup wrapper interactively first or use
azd up; direct provision requires configured setup identity and saved options.

The selected environment must explicitly contain its tenant and subscription.
All wizard reads/writes use that environment selector, and process or explicit
selectors that disagree fail closed. An explicit resource-group name is preserved;
otherwise every stage now uses `rg-<environment>` (case preserved). Existing
`rg-<lower-environment>-<location>` groups are unchanged when their name is saved.
Postprovision still asks separately for login and exact-plan approval. Its process
cannot inherit a preup Graph session. Full setup therefore fails preflight when
interactive approval is unavailable. The existing Automation access-preservation
path skips that interactivity requirement, not the existing identity/configuration
validation or the consumer's exact live-resource checks. No new no-setup mode is
introduced.

This repair does not recover older unreceipted groups. A later GET, tags, deployment
success or Activity Log cannot establish the required original 201 create response.
A creation race returning 200 or uncertain Pending receipt remains blocked.

## Hooks 4.0.2 migration from 4.0.1

Synchronize the canonical hook files and component lock together from the exact
reviewed source revision. Managed identity setup uses the existing
`runtimePrincipalId` binding captured from the verified deployment. Azure DevOps
setup checks every applied endpoint-binding receipt associated with the verified
application. Each present application or principal ID in those receipts must
agree with the verified Graph target. A matching explicit runtime principal
binding suffices once those assertions agree. Without that binding, exactly one
applied endpoint receipt must match the selected organization, project, endpoint,
application IDs and verified federation tuple, with explicit ready and non-draft
state. Setup stops
when the deployment lacks either applicable binding, including for adopted
identities that lack binding evidence. Do not edit existing journals to create
that evidence.

Both Azure DevOps cleanup paths require a successful pipeline-permissions
response for the exact endpoint or project-qualified repository. The response
must explicitly include a boolean all-pipelines authorization and an array of
pipeline IDs with boolean authorization. Missing or incomplete inventories,
including a permissions-route 404 for a still-present parent, block deletion.

From hooks 4.4.7, PreDown checks these dependencies before lock removal.
PostDown reads them again for the preview, when rebuilding the approved plan
and immediately before marking each affected target for deletion. Each
permission GET must return HTTP 200 without a redirect, Content-Range or
x-ms-continuationtoken header. The response must be one JSON object with
unique names at every depth. Top-level error, errors, continuationToken,
nextLink and @odata.nextLink members block cleanup regardless of case or
value, including null. A denied pipeline still needs a valid unique ID.

On failure, retain the journal and review a fresh plan after resolving the
incomplete read. Earlier completed operations keep their checkpoints.
Independent parent absence checks still apply. These reads provide no
conditional delete or authority to restore shared resources.
