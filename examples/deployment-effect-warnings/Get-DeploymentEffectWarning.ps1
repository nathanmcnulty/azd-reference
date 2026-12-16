#Requires -Version 7.5

[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('azd-device-cleanup', 'azd-pim')]
    [string] $Template,

    [Parameter(Mandatory)]
    [ValidateSet('firstRun', 'rerun', 'teardown')]
    [string] $Phase,

    [ValidateSet('Text', 'Json')]
    [string] $Format = 'Text'
)

$ErrorActionPreference = 'Stop'
$records = Get-Content -LiteralPath (Join-Path $PSScriptRoot "$Template.json") -Raw | ConvertFrom-Json
$record = @($records | Where-Object phase -EQ $Phase)
if ($record.Count -ne 1) {
    throw 'Expected exactly one reviewed warning for this template and phase.'
}
$record = $record[0]
$json = $record | ConvertTo-Json -Depth 8
if (-not ($json | Test-Json -SchemaFile (Join-Path $PSScriptRoot 'deployment-effect-warning.schema.json'))) {
    throw 'Invalid deployment effect warning record.'
}
if ($Format -eq 'Json') {
    $json
    return
}

$messages = @{
    'device-fresh' = 'A fresh installation can publish and attach an inert runbook. Disable, delete and both attribute writes are off in this path even though the installation can grant access.'
    'device-resources' = 'Provisioning can create Azure resources, configure groups, and grant tenant and vault permissions. Exact assets, grants and group ownership require the template preview.'
    'device-linked' = 'A verified existing link retains its schedule pins and effective published defaults. Active device settings can remain active. Fresh-install defaults do not describe this rerun.'
    'device-linked-writes' = 'A verified linked rerun can restore missing vault RBAC or Microsoft Graph app-role grants and republish the runbook.'
    'device-partial' = 'A verified inert partial install may be repaired. A missing or ambiguous link needs reconciliation. The warning cannot determine which case applies.'
    'device-arm-down' = 'Azure teardown can remove the resource group and its resources. A delete lock can block removal. Verify group scope and any shared resources separately.'
    'device-retained' = 'Groups and memberships, earlier device changes and forwarded events can remain. Purge protection can retain the soft-deleted vault and archives during the retention period.'
    'pim-plan' = 'In the generic azd plan mode, Azure provisioning can occur before the postprovision Graph plan. The plan performs no Entra writes and optional Azure modules are disabled in this mode.'
    'pim-enforce' = 'Enforced mode can change authentication contexts, Conditional Access and selected role activation rules, and deploy optional Azure resources. Effective scope and ownership require the template plan and state.'
    'pim-rerun' = 'The generic hooks plan against existing state. Pending changes and drift must be reconciled before retry. The native read-only planner does not load that state and cannot assess retry safety.'
    'pim-rerun-apply' = 'A generic PIM rerun in enforced mode can invoke Invoke-AzdPimApply and mutate tenant policy.'
    'pim-owned' = 'With tenant cleanup enabled and matching saved tenant state, predown can delete Conditional Access policies recorded as solution-created.'
    'pim-adopted' = 'With the same cleanup conditions, predown can restore recorded prior properties of adopted Conditional Access policies. This describes a state-backed branch of the hook.'
    'pim-retained' = 'Tenant cleanup defaults to off. Authentication contexts and PIM role rules remain even when Conditional Access cleanup runs.'
    'pim-session-revocation-retained' = 'If previously configured, tenant cleanup leaves the session-revocation app registration and service principal, Graph permissions, custom extensions, and custom-extension role links in place. Their existence is unknown.'
    'pim-azure-down' = 'Azure teardown can affect the selected resource group independently of tenant cleanup. Exact contents and retained external dependencies are unknown.'
}

$source = $record.source
"Deployment effects | $($record.phase) | $($source.repository)@$($source.commit) ($($source.directory))"
'Pinned source review only. Target state is unknown. This warning grants no approval.'
foreach ($effect in $record.effects) {
    "[$($effect.disposition)] $($messages[$effect.code])"
    "  Source files: $($effect.evidence -join ', ')"
}
