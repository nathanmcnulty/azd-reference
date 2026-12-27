# Delegated Microsoft Graph authentication

`graph-delegated-authentication` coordinates a single operator-selected Microsoft
Graph PowerShell session. It is intentionally separate from deployment validation
and from solution-specific permission planning.

## Consumer responsibilities

The consuming solution must:

- calculate the complete permission set from its enabled features before calling
  the component;
- obtain the expected tenant from its trusted azd/Azure context;
- provide the exact expected administrator account selected for the run;
- choose a harmless read-only probe covered by the requested permissions;
- select `ContextScope Process` when token caching must stay in the current process;
- explicitly authorize an interactive broker/browser connection; and
- explicitly authorize replacing a mismatched inherited context.

The component does not discover permissions, install modules, acquire Azure CLI
tokens, build Graph requests, or disconnect an inherited session.

## Example

```powershell
$scopes = Resolve-AzdGraphScopeSet -Scope @(
    'Policy.Read.All'
    'RoleManagement.Read.Directory'
)

$session = Connect-AzdGraphSession `
    -TenantId $tenantId `
    -Environment Global `
    -ContextScope Process `
    -ExpectedAccount $administratorUpn `
    -Scopes $scopes `
    -ProbeUri '/v1.0/roleManagement/directory/roleDefinitions?$top=1&$select=id' `
    -AllowInteractive
```

Without `-AllowInteractive`, the command only inspects and probes an existing
context. It fails rather than opening authentication. A mismatched existing
tenant, client application, cloud, account or selected context scope also requires
`-AllowContextReplacement`; this prevents an ordinary lifecycle hook from silently
changing the operator's Graph identity. The new Process mode refuses an inherited
non-Process context even with replacement authorization: use a fresh `pwsh
-NoProfile` process instead. This avoids calling the SDK's failure cleanup against
an inherited persistent context.

The returned object contains tenant, verified `clientId`, environment, account,
context type, granted
scope names, and reuse/probe status. It never contains an access token.

Version 1.1.0 makes context scope explicit. `CurrentUser` remains the default for
existing generic callers; Maester pins `Process`. Both reuse and post-connection
verification must match the selected scope. A later request still performs a
read-only probe because cached metadata alone does not prove a usable token.

`Process` selects the SDK's in-memory token cache. It does **not** promise that the
SDK never touches shared state: the official Graph 2.41.0 implementation still
reads/writes an authentication-record file, can delete that record during failure
cleanup, and can internally switch from browser authentication to device code
when the browser cannot open. The coordinator does not request that fallback,
disconnect sessions, delete caches or alter SDK settings; those facts are narrower
than an isolation guarantee. Do not continue an unexpected device-code prompt.
Native qualification must review the actual SDK behavior and the operator's
shared-record risk before sign-in. A fresh process avoids inheriting another
session's AuthContext but does not by itself isolate this on-disk record.

See Microsoft's [context-scope guidance](https://learn.microsoft.com/en-us/powershell/microsoftgraph/authentication-commands#connect-to-an-environment-as-a-different-identity),
[Graph 2.41 token-cache and fallback implementation](https://github.com/microsoftgraph/msgraph-sdk-powershell/blob/v2.41.0/src/Authentication/Authentication.Core/Utilities/AuthenticationHelpers.cs),
and [connection failure cleanup](https://github.com/microsoftgraph/msgraph-sdk-powershell/blob/v2.41.0/src/Authentication/Authentication/Cmdlets/ConnectMgGraph.cs).

The component requires Microsoft.Graph.Authentication 2.30.0 or later. Repository
CI uses 2.38.0; the Maester setup boundary is additionally tested with exact 2.41.0.
Installation and update policy remain solution-owned. Offline tests qualify
coordinator decisions, not real broker/cache behavior.

## Client selection

Version 1.3.0 uses the Microsoft Graph PowerShell SDK's default Microsoft Graph
Command Line Tools application when `ExpectedClientId` is omitted. It calls
`Connect-MgGraph` with the requested scopes and leaves client selection to the
SDK, then verifies the resulting client ID. Interactive sign-in and consent
follow the normal SDK and tenant policies.

Existing callers with an explicitly configured application may still bind that
client with `-ExpectedClientId`. Inherited and newly connected contexts must
match the expected client, tenant, cloud, account, context scope, and requested
permissions before a read-only probe can qualify the session.
