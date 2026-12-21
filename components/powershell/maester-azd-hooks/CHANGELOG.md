# Changelog

## 1.0.3 - 2026-12-21

- Compare pipeline ownership, branch, YAML and deletion checkpoints ordinally before issuing or resuming deletion. Keep the existing exact-ID and revision requirements.

## 1.0.2

- Verify the recorded Azure DevOps branch and revision before deleting a pipeline definition.
- Checkpoint DELETE intent and positive acknowledgement for the exact owned definition. Resume absence verification without repeating DELETE after acknowledgement, and retain unresolved intent when no acknowledgement was recorded.

## 1.0.1 - 2026-12-21

- Maintenance backport for consumers on 1.0.0. Preserve adopted and legacy pipelines. Delete only a verified owned definition selected by its exact creation receipt.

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
