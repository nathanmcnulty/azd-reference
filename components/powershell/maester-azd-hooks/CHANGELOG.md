# Changelog

## 4.6.0

- Use the standard Graph PowerShell SDK client for delegated setup and cleanup.
  Select the expected account from Azure CLI or an explicit UPN override.
- Remove the setup app prompt and tenant-owned app lookup. Keep exact runtime
  identity, scope, plan and ownership checks.

## 4.5.2

- Propose an explicit first-install Automation journal for the reviewed 2.2.0 grant plan and the exact unused Ready receipt. Hold both lifecycle locks through setup. No adoption, recovery or deletion authority is added.

## 4.5.1

- Separate Function Review and Apply planner modes from common sessions. Require the reviewed first-generation receipt ID, locked journal and approved assignment tuple for each Function request. The lifecycle hold remains.

## 4.5.0

- Propose an explicit Function-only Maester 2.2.0 managed identity contract with five reads, optional mail, verified setup session, independent approval and journal requirements. The shared profiles remain unchanged. This path requires graph-delegated-authentication 1.2.0.

## 4.4.8

- Review an optional create observation against the original Pending receipt. Report the current group marker separately and retain the block on every recovery action.
- Reject partial or contradictory ARM responses before reporting group presence, absence or inventory, or accepting creation proof.

## 4.4.7

- Check owned Azure DevOps endpoint and repository dependencies before unlock. Require complete, duplicate-free pipeline permission responses at preview and final revalidation as well.

## 4.4.6

- Add opt-in, read-only inventory review for a proven created group whose infrastructure receipt remains incomplete. Observed IDs remain unclassified.

## 4.4.5

- Validate PostDown absence directly from raw ARM JSON so provider fields cannot hide a conflicting envelope or target.

## 4.4.4

- Require typed, exact-target ARM absence before PostDown external cleanup, including at each destructive boundary.

## 4.4.3

- Retain bounded observations of structured resource-group create responses that lack ownership proof, separately from the unresolved Pending receipt.

## 4.4.2 - 2026-12-21

- Add the explicit Maester 2.2.0 permission contract for preprovision, wizard and Graph grant plan/apply. Preserve the legacy Minimal and Extended role sets and bind the runtime version and selected profile to approval.


## 4.4.1 - 2026-12-21

- Require typed ARM resource-group absence before recording a new ownership intent or creating infrastructure.

## 4.4.0 - 2026-12-21

- Verify exact absence of terminal journaled ARM locks and role assignments at owned scopes before completed-down reset. Reject ambiguous JSON and non-scalar ARM subscription and azd environment identity fields.

## 4.3.3 - 2026-12-21

- Persist the exact Azure DevOps pipeline DELETE acknowledgement before absence verification so PostDown can resume without repeating a DELETE. Keep first-time 404 and interrupted acknowledgements blocked for reconciliation.
- Compare Azure DevOps pipeline branch and YAML paths ordinally, preserving case sensitivity and rejecting a visually equivalent but different path.

## 4.3.2 - 2026-12-21

- Add report-only journal inventories for Azure DevOps service endpoint project references and pipeline permissions, with exact observed after-state required to acknowledge a complete receipt.

## 4.3.1 - 2026-12-21

- Verify the exact journal-owned Azure DevOps pipeline definition before predown allows Azure unlock or teardown.

## 4.3.0 - 2026-12-21

- Record verified terminal down evidence and allow another generation when the previous infrastructure and empty setup journal are reconciled. Generation-aware setup and cleanup use an exact infrastructure ownership ID.

## 4.2.0 - 2026-12-21

- Add an explicit, approval-bound switch for an interrupted infrastructure-only generation. Preserve the predecessor receipt and require a new create proof for the successor.

## 4.1.1 - 2026-12-21

- Add report-only observations for exact journaled Entra applications, service principals, and Azure DevOps repositories.

## 4.1.0 - 2026-12-21

- Add offline infrastructure and setup journal review plus optional ARM observations for recovery triage. All decisions remain blocked.

## 4.0.4 - 2026-12-16

- Let consuming hosts validate the verified wizard target before any ownership receipt or Azure group create. Hosts can request the existing ownership result for downstream metadata without rerunning the initializer.

## 4.0.3 - 2026-12-07

- Use `[StringComparison]::Ordinal` for `azd` environment identity checks in `Maester-InfrastructureOwnership.psm1` (named `azd env get-values` read, process ambient `AZURE_ENV_NAME` check, and receipt `binding.environmentName` verification) to reject case-only and linguistic (soft-hyphen) mismatches before any receipt or ARM write, while preserving case-insensitive ARM resource ID handling.

## 4.0.2 - 2026-11-29

- Reject a location change on the final selected-environment read before creating an infrastructure receipt or resource group.
- Keep deployment targets bound to a named azd environment and use ownership receipts for cleanup. This replaces the 2.2.0 snapshot-based preup and predown contract for migrated callers. Legacy snapshot-only cleanup remains unavailable under the owned lifecycle.

- Require complete, typed, resource-bound pipeline permission inventories before deleting an owned Azure DevOps endpoint or repository.
- Bind journaled Graph grants to the deployment’s exact runtime principal or its applied Azure DevOps endpoint binding and verified federated identity. See the [migration contract](../../../docs/maester-owned-lifecycle.md#hooks-402-migration-from-401).

## 4.0.1 - 2026-10-20

- Integrate ownership receipts with the verified Process setup client, federated target checks and lossless credential timestamp handling. Checkpoint a mismatched Graph grant response directly as a conflict.
- Resolve Unix process inspection explicitly as a native application, avoiding PowerShell alias ambiguity and Windows analyzer findings. Ownership and prompt-detection semantics are unchanged.

## 4.0.0 - 2026-10-20

- Breaking: preup and preprovision require explicit project root, environment and solution. Run shared prerequisite and owned resource-group creation preflight in preup before native azd up provider initialization, and in the project preprovision hook for direct provision.
- Bind wizard reads/writes to the selected environment, use one default resource-group name (`rg-<environment>`), and revalidate the target after configuration. Preprovision validates saved options without repeating interactive prompts.
- Fail unavailable required postprovision interactivity before ARM creation; do not treat a preflight Graph session as authentication for another process. Preserve the existing Automation access-preserving path. No grants or context replacement occur during preflight.
- Keep the exact live 404, durable Pending and matching PUT 201 ownership proof. Existing or ambiguous groups are never adopted. See the migration section in `docs/maester-owned-lifecycle.md`.

## 3.1.1 - 2026-10-20

- Stop the interactive down-hook path before owned-lock removal when remaining cleanup records require postdown prompts that this process cannot collect. Preserve read-only plans, terminal journals and explicit noninteractive cleanup calls.
- Explain the separate postdown Process session before Azure deletion and direct recovery through the canonical entrypoint, where fresh normal-browser sign-in can be selected separately from cleanup approval. No token/session transfer or new scopes are introduced.
- Exercise the actual entrypoint in fresh PowerShell subprocesses with provider-boundary fixtures. Actual azd and live provider acceptance remain separately required.

## 3.1.0 - 2026-10-20

- Support an explicitly linked successor receipt only for publication into an already receipted, deployment-owned Azure DevOps repository. Bind each update to the preceding applied commit and preserve every immutable receipt and pending outcome.
- Validate the terminal publication in the owned branch during cleanup; reject branched, cross-target or unresolved publication histories. Shared/adopted repository restoration and other mutation generations remain unsupported.
- This enables separate unrun-pipeline preparation and approved scheduled-file publication in the Azure DevOps host without broad pipeline authorization or a general ownership-reset mechanism.

## 3.0.1 - 2026-10-20

- Reuse loaded consent-plan and setup-helper dependencies during nested permission planning and infrastructure ownership imports. Preserve the calling setup entrypoint's approval commands, helper exports and verified process-scoped session through plan and apply.
- Add real nested-planner/import regressions for dry runs, approved application, rejected stale approval and subsequent helper operations. Provider requests are stubbed; this source qualification does not establish live setup or cleanup behavior.

## 3.0.0 - 2026-10-19

- Breaking: replace configuration/name-based best-effort cleanup with ownership-receipted lifecycle hooks. Legacy or ambiguous ownership blocks automatic down instead of guessing what to delete.
- Persist each approved external write intent and exact response identity under a selected-environment lifetime lock; preserve earlier records on failures and no-op reruns.
- Capture fresh dedicated resource-group creation only from an exact ARM 201 response and bind declared infrastructure IDs. Reused groups, foreign listed resources/locks, changed source and uncertain outcomes fail closed.
- Separate explicit owned-lock approval in predown from fresh-approved external cleanup in postdown after exact ARM absence. Canceling azd leaves external authorization unchanged; separately approved unlocks remain removed.
- Preserve external administrator setup clients and adopted/shared objects. Unsupported shared restoration remains a visible blocker; no implicit extra Graph consent or runtime self-grant authority.
- See [ownership lifecycle and recovery boundaries](../../../docs/maester-owned-lifecycle.md). Source qualification does not establish live provider cleanup or actual azd cancellation behavior.

## 2.2.0 - 2026-12-11

- Let host wrappers pass their already validated azd environment snapshot to standard preup and predown. The hooks consume that snapshot without rereading azd or substituting process values. Explicit predown snapshots require the selected subscription and reject legacy Exchange RBAC cleanup that can switch to an interactive account. Existing calls without a snapshot retain their behavior.

## 2.1.0 - 2026-10-19

- Pin Maester setup to process-scoped token caching through coordinator 1.1.0. Refuse inherited non-Process contexts rather than risk SDK failure cleanup against a persistent context; document SDK shared-record/internal-fallback limitations.

- Add an explicit federated-application runtime target contract while retaining managed identity as the default. Bind tenant-local application/service-principal IDs and an exact issuer, subject and token-exchange audience before planning grants.
- Include all preserved federated trusts and nonsecret application/service-principal credential metadata in the reviewed plan hash. Never grant assessment roles to the captured setup client.
- Require the host to validate its deployment endpoint independently; application registration, service-connection creation and federated trust establishment require separate approved bootstrap plans.
- Keep the same Maester 2.3.0 permission manifest and optional-capability boundaries. No runtime self-grant permissions or automatic bootstrap are added to the canonical helper.

## 2.0.0 - 2026-10-19

- Breaking: use the tenant-owned delegated setup client with explicit tenant/account/client binding and the canonical Graph coordinator; remove Azure CLI Graph tokens and the global SDK command shadow.
- Collect Full/Minimal explicitly, preserve legacy Extended, and keep mail and report-setting writes separate.
- Load the reviewed Maester 2.3.0 permission manifest and plan exact managed-identity application-role deltas before writes. Require current plan approval for every expansion; preserve existing grants and verify exact readback.
- Require setup client bootstrap by an authorized administrator; runtime managed identities cannot self-consent.
- See [consent flow and migration](../../../docs/maester-consent-flow.md). Source-only pilot; no automatic existing-consumer adoption or live qualification.

## 1.0.0 - 2026-10-18

- Breaking: require explicit tenant/subscription scope for token requests and an explicit TenantId for Exchange connections; remove unverified interactive Exchange fallback.
- Validate current ARM subscription identity, tenant and Enabled state with an explicitly scoped fresh read before preup can create a resource group.
- Require AZURE_TENANT_ID for targeted preup, honoring the process environment before the selected azd environment.
- Preserve account-shaped id, name, tenantId and state fields for callers; reject missing/invalid context and token response scope metadata.
- Require a tenant for the Azure login helper and provide normal broker/browser login guidance without device-code authentication.
- See [caller migration](../../../docs/maester-target-context.md). This is a source-only pilot candidate; no release, consumer adoption or Azure validation is implied.

## 0.1.7 - 2026-10-15

- Bind every Graph permission lookup, assignment page, grant and readback to the explicitly selected tenant.
- Enumerate all existing assignments with bounded, same-collection HTTPS continuation handling before granting.
- Validate requested enabled application roles before mutation and verify exact assignment tuples before reporting completion.
- Preserve the Minimal, Extended, Mail.Send and explicit role selections.

## 0.1.6 - 2026-10-07

- Validate the optional Web App security group Object ID as a non-empty GUID before persisting wizard settings.
- Give interactive users group lookup and Web App skip guidance while keeping non-interactive failures explicit.

## 0.1.5 - 2026-09-20

- Avoid passing mutually exclusive tenant and subscription selectors to Azure CLI token acquisition.

## 0.1.4 - 2026-09-20

- Allow Azure CLI access-token requests to target an explicit subscription.

## 0.1.3 - 2026-09-20

- Retry Azure DevOps service-connection deletion while pipeline cleanup is asynchronous.

## 0.1.2 - 2026-09-20

- Preserve pre-existing Azure DevOps repositories during environment teardown.

## 0.1.1 - 2026-09-20

- Retry managed identity principal discovery while ARM identity propagation completes.

## 0.1.0 - 2026-09-19

- Initial pilot release extracted from the azd-maester shared hook and permission helpers.
