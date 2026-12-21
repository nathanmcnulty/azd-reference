[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string] $RegistryPath,

    [string] $OutputPath,

    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [string] $InventoryDirectory,

    [ValidateNotNullOrEmpty()]
    [string] $LifecycleEvidencePath,

    [switch] $AsJson
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$maxInputBytes = 5MB
$schemaPath = Join-Path ([System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))) 'schemas/lab-environments.schema.json'

function Get-PropertyValue {
    param(
        [Parameter(Mandatory)] $InputObject,
        [Parameter(Mandatory)][string[]] $Names
    )

    if ($null -eq $InputObject) { return $null }
    foreach ($name in $Names) {
        if ($InputObject.PSObject.Properties.Name -contains $name) {
            return $InputObject.$name
        }
    }
    return $null
}

function Get-TagMap {
    param($InputObject)

    $result = @{}
    $tagObject = Get-PropertyValue -InputObject $InputObject -Names @('tags')
    if ($null -ne $tagObject) {
        foreach ($property in $tagObject.PSObject.Properties) {
            $result[[string] $property.Name] = [string] $property.Value
        }
    }
    return $result
}

function Get-ResourceGroupName {
    param($InputObject)

    foreach ($field in @('resourceGroup', 'resourceGroupName')) {
        $direct = Get-PropertyValue -InputObject $InputObject -Names @($field)
        if ($null -ne $direct -and -not [string]::IsNullOrWhiteSpace([string] $direct)) {
            return [string] $direct
        }
    }
    $id = [string] (Get-PropertyValue -InputObject $InputObject -Names @('id'))
    if ($id -match '(?i)/resourceGroups/([^/]+)') {
        return [System.Uri]::UnescapeDataString($Matches[1])
    }
    return $null
}

function Assert-InventoryShape {
    param(
        [Parameter(Mandatory)][AllowEmptyCollection()][array] $Data,
        [Parameter(Mandatory)][ValidateSet('groups', 'resources')][string] $Kind,
        [Parameter(Mandatory)][string] $SubscriptionId
    )

    foreach ($item in $Data) {
        if ($null -eq $item -or $item -is [string] -or $item -is [ValueType]) {
            throw 'Inventory entries must be JSON objects.'
        }
        $name = [string] (Get-PropertyValue -InputObject $item -Names @('name'))
        $id = [string] (Get-PropertyValue -InputObject $item -Names @('id'))
        if ($Kind -eq 'groups' -and [string]::IsNullOrWhiteSpace($name)) {
            throw 'Resource groups must include a name.'
        }
        if ($Kind -eq 'resources' -and [string]::IsNullOrWhiteSpace($name) -and [string]::IsNullOrWhiteSpace($id)) {
            throw 'Resources must include a name or id.'
        }
        $itemSubscription = Get-PropertyValue -InputObject $item -Names @('subscriptionId')
        if ($null -ne $itemSubscription -and [string] $itemSubscription -and [string] $itemSubscription -ine $SubscriptionId) {
            throw 'Inventory entry subscription does not match its file.'
        }
        $idResourceGroup = $null
        if (-not [string]::IsNullOrWhiteSpace($id)) {
            $idPattern = if ($Kind -eq 'groups') {
                '^/subscriptions/([^/]+)/resourceGroups/([^/]+)$'
            }
            else {
                '^/subscriptions/([^/]+)/resourceGroups/([^/]+)/providers/[^/]+(?:/[^/]+/[^/]+)+$'
            }
            if ($id -notmatch $idPattern) {
                throw 'Inventory entry ARM ID does not identify the expected scope.'
            }
            if ($Matches[1] -ine $SubscriptionId) {
                throw 'Inventory entry subscription does not match its file.'
            }
            $idResourceGroup = [System.Uri]::UnescapeDataString($Matches[2])
            if ([string]::IsNullOrWhiteSpace($idResourceGroup) -or $idResourceGroup.Contains('/')) {
                throw 'Inventory entry ARM ID has an invalid resource group.'
            }
            if ($Kind -eq 'groups' -and $name -ine $idResourceGroup) {
                throw 'Inventory group name does not match its ARM ID.'
            }
        }
        if ($Kind -eq 'resources') {
            $resourceGroup = $idResourceGroup
            foreach ($field in @('resourceGroup', 'resourceGroupName')) {
                $direct = Get-PropertyValue -InputObject $item -Names @($field)
                if ($null -eq $direct -or [string]::IsNullOrWhiteSpace([string] $direct)) { continue }
                if ($direct -isnot [string] -or ($resourceGroup -and $direct -ine $resourceGroup)) {
                    throw 'Inventory resource group metadata is inconsistent.'
                }
                $resourceGroup = $direct
            }
            if ([string]::IsNullOrWhiteSpace([string] $resourceGroup)) {
                throw 'Resources must identify a resource group.'
            }
        }
    }
}

function Get-ExpectedTagMap {
    param(
        [Parameter(Mandatory)] $Solution,
        [Parameter(Mandatory)] $Environment
    )

    $custom = Get-PropertyValue -InputObject $Solution -Names @('desiredTags')
    $environmentValue = [string] $Environment.name
    $defaults = [ordered]@{
        solution = [string] $Solution.id
        'lab-environment' = $environmentValue
        owner = 'unassigned'
        'cost-center' = 'unassigned'
        portfolio = 'azd'
        environment = $environmentValue
        'managed-by' = 'azd'
    }
    foreach ($key in @('solution', 'lab-environment', 'owner', 'cost-center', 'portfolio', 'environment', 'managed-by')) {
        if ($null -ne $custom -and $custom.PSObject.Properties.Name -contains $key) {
            $defaults[$key] = [string] $custom.$key
        }
    }
    return $defaults
}

function Compare-Tag {
    param(
        [Parameter(Mandatory)][hashtable] $Tags,
        [Parameter(Mandatory)][string] $Key,
        [Parameter(Mandatory)][string] $Expected
    )

    if (-not $Tags.ContainsKey($Key)) {
        return [pscustomobject] [ordered]@{
            expected = $Expected
            observed = $null
            state = 'missing'
        }
    }
    $observed = [string] $Tags[$Key]
    return [pscustomobject] [ordered]@{
        expected = $Expected
        observed = $observed
        state = if ($observed -ceq $Expected) { 'match' } else { 'mismatch' }
    }
}

function Assert-LifecycleJsonMemberUniqueness {
    param([System.Text.Json.JsonElement] $Element)

    if ($Element.ValueKind -eq [System.Text.Json.JsonValueKind]::Object) {
        $names = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach ($property in $Element.EnumerateObject()) {
            if (-not $names.Add($property.Name)) { throw 'Lifecycle evidence has duplicate JSON members.' }
            Assert-LifecycleJsonMemberUniqueness -Element $property.Value
        }
    }
    elseif ($Element.ValueKind -eq [System.Text.Json.JsonValueKind]::Array) {
        foreach ($item in $Element.EnumerateArray()) { Assert-LifecycleJsonMemberUniqueness -Element $item }
    }
}

function Read-InventoryArray {
    param([Parameter(Mandatory)][string] $Path, [switch] $RejectDuplicateMembers)

    if ((Get-Item -LiteralPath $Path).Length -gt $maxInputBytes) { throw 'Inventory input exceeds the size limit.' }
    $raw = Get-Content -LiteralPath $Path -Raw
    if ($RejectDuplicateMembers) {
        $document = [System.Text.Json.JsonDocument]::Parse($raw)
        try { Assert-LifecycleJsonMemberUniqueness -Element $document.RootElement }
        finally { $document.Dispose() }
    }
    $data = ConvertFrom-Json -InputObject $raw -NoEnumerate -DateKind String
    if ($data -isnot [array]) { throw 'Inventory input must be a JSON array.' }
    return ,$data
}

function Get-InventoryResult {
    param(
        [Parameter(Mandatory)][string] $SubscriptionId,
        [Parameter(Mandatory)][ValidateSet('groups', 'resources')][string] $Kind
    )

    $inventoryPath = Join-Path $InventoryDirectory "$Kind-$SubscriptionId.json"
    if (-not (Test-Path -LiteralPath $inventoryPath -PathType Leaf)) {
        return [pscustomobject]@{ status = 'unknown'; data = @(); finding = "inventoryMissing:$Kind" }
    }
    try {
        $data = Read-InventoryArray -Path $inventoryPath
        Assert-InventoryShape -Data $data -Kind $Kind -SubscriptionId $SubscriptionId
        return [pscustomobject]@{ status = 'complete'; data = $data; finding = $null }
    }
    catch {
        return [pscustomobject]@{ status = 'failed'; data = @(); finding = "inventoryInvalid:$Kind" }
    }
}

function Read-LifecycleEvidence {
    param([string] $Path, [string] $TenantId, [string[]] $SubscriptionIds)

    $byGroup = [hashtable]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($entry in (Read-InventoryArray -Path $Path -RejectDuplicateMembers)) {
        $groupId = Get-PropertyValue -InputObject $entry -Names @('resourceGroupId')
        if ($groupId -isnot [string] -or $groupId -cnotmatch '\A[!-~]+\z' -or
            $groupId -notmatch '\A/subscriptions/([0-9a-f-]{36})/resourceGroups/[a-z0-9._()-]{1,90}\z' -or
            -not $SubscriptionIds.Contains($Matches[1].ToLowerInvariant()) -or $groupId.EndsWith('.', [StringComparison]::Ordinal) -or
            $entry.tenantId -isnot [string] -or -not [string]::Equals($entry.tenantId, $TenantId, [StringComparison]::OrdinalIgnoreCase) -or
            -not [object]::Equals($entry.version, '1')) {
            throw 'Lifecycle evidence must use the expected tenant and a declared resource-group scope.'
        }
        if ($byGroup.ContainsKey($groupId)) { throw 'Lifecycle evidence repeats a resource group.' }
        $operationId = [guid]::Empty
        $observedAt = [datetimeoffset]::MinValue
        if ($entry.operationId -isnot [string] -or $entry.operationId -cnotmatch '\A[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}\z' -or
            -not [guid]::TryParseExact($entry.operationId, 'D', [ref] $operationId) -or $operationId -eq [guid]::Empty -or
            $entry.observedAtUtc -isnot [string] -or $entry.observedAtUtc -cnotmatch '\A[0-9]{4}(?:-[0-9]{2}){2}T[0-9]{2}(?::[0-9]{2}){2}(\.[0-9]{1,7})?Z\z' -or
            -not [datetimeoffset]::TryParse($entry.observedAtUtc, [ref] $observedAt) -or $observedAt -gt [datetimeoffset]::UtcNow -or
            ($null -ne $entry.sourceRevision -and ($entry.sourceRevision -isnot [string] -or $entry.sourceRevision -cnotmatch '\A[0-9A-Fa-f]{40}\z')) -or
            $entry.provisioningStatus -isnot [string] -or $entry.provisioningStatus -cnotmatch '\A(?:failed|canceled|succeeded|unknown)\z' -or
            $entry.processStatus -isnot [string] -or $entry.processStatus -cnotmatch '\A(?:failed|interrupted|succeeded|unknown)\z' -or
            $entry.lockInventoryStatus -isnot [string] -or $entry.lockInventoryStatus -cnotmatch '\A(?:complete|unknown)\z') {
            throw 'Lifecycle evidence contains an invalid operation, source revision, timestamp or status.'
        }
        if ($entry.lockInventoryStatus -ceq 'complete') {
            if ($entry.locks -isnot [array]) { throw 'Complete lock evidence requires a JSON array.' }
            $seenLocks = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            $scopePattern = '\A' + [regex]::Escape($groupId) + '(?:/providers/[a-z0-9.]+(?:/[a-z0-9._()-]+/[a-z0-9._()-]+){1,16})?/providers/Microsoft\.Authorization/locks/[a-z0-9._()-]+\z'
            foreach ($lock in $entry.locks) {
                if ($lock.id -isnot [string] -or $lock.id.Length -gt 2048 -or $lock.id -cnotmatch '\A[!-~]+\z' -or
                    $lock.id -notmatch $scopePattern -or $lock.id -match '(?:\A|/)\.{1,2}(?:/|\z)' -or -not $seenLocks.Add($lock.id) -or
                    $lock.level -isnot [string] -or $lock.level -cnotmatch '\A(?:CanNotDelete|ReadOnly)\z') {
                    throw 'Lock evidence contains a duplicate, invalid or out-of-scope lock.'
                }
            }
        }
        elseif ($null -ne $entry.locks) { throw 'Unknown lock coverage requires a null lock inventory.' }
        $byGroup[$groupId] = $entry
    }
    return $byGroup
}

function Get-LifecycleEvidenceStatus {
    param($Entry, [string] $SourceRevision, [string] $Presence)

    if ($null -eq $Entry) {
        return [ordered]@{ disposition = 'unknown'; lockInventoryStatus = 'unknown'; lockCount = $null }
    }
    $sourceStatus = if (-not $Entry.sourceRevision -or $SourceRevision -cnotmatch '\A[0-9A-Fa-f]{40}\z') { 'unknown' }
    elseif ([string]::Equals($Entry.sourceRevision, $SourceRevision, [StringComparison]::OrdinalIgnoreCase)) { 'matchesRegistry' }
    else { 'differsFromRegistry' }
    $lockCount = if ($Entry.lockInventoryStatus -ceq 'complete') { $Entry.locks.Count } else { $null }
    $lockStatus = $Entry.lockInventoryStatus
    if ($Presence -eq 'missing' -and $lockCount -gt 0) {
        $lockStatus = 'conflicting'
        $lockCount = $null
    }
    $disposition = if ($Entry.provisioningStatus -cin @('failed', 'canceled') -or $Entry.processStatus -cin @('failed', 'interrupted')) {
        'ownershipReviewRequired'
    }
    else { 'notQualified' }
    return [ordered]@{
        operationId = $Entry.operationId
        observedAtUtc = $Entry.observedAtUtc
        sourceStatus = $sourceStatus
        provisioningStatus = $Entry.provisioningStatus
        processStatus = $Entry.processStatus
        disposition = $disposition
        lockInventoryStatus = $lockStatus
        lockCount = $lockCount
    }
}

function Get-TagDrift {
    param(
        [Parameter(Mandatory)] $ExpectedTags,
        [Parameter(Mandatory)] $Group,
        [Parameter(Mandatory)][AllowEmptyCollection()][array] $Resources,
        [Parameter(Mandatory)][string] $ResourceGroup
    )

    $groupTags = Get-TagMap -InputObject $Group
    $groupDrift = [ordered]@{}
    $compatibilityDrift = [ordered]@{}
    $hasGroupDrift = $false
    foreach ($key in @('solution', 'lab-environment', 'owner', 'cost-center', 'portfolio')) {
        $comparison = Compare-Tag -Tags $groupTags -Key $key -Expected ([string] $ExpectedTags[$key])
        $groupDrift[$key] = $comparison
        if ($comparison.state -ne 'match') { $hasGroupDrift = $true }
    }
    foreach ($key in @('environment', 'managed-by')) {
        $compatibilityDrift[$key] = Compare-Tag -Tags $groupTags -Key $key -Expected ([string] $ExpectedTags[$key])
    }

    $resourceDriftCount = 0
    $compatibilityResourceDriftCount = 0
    foreach ($resource in $Resources) {
        if ((Get-ResourceGroupName -InputObject $resource) -ine $ResourceGroup) { continue }
        $tags = Get-TagMap -InputObject $resource
        foreach ($key in @('solution', 'lab-environment', 'owner', 'cost-center', 'portfolio')) {
            $comparison = Compare-Tag -Tags $tags -Key $key -Expected ([string] $ExpectedTags[$key])
            if ($comparison.state -ne 'match') {
                $resourceDriftCount++
                break
            }
        }
        foreach ($key in @('environment', 'managed-by')) {
            $comparison = Compare-Tag -Tags $tags -Key $key -Expected ([string] $ExpectedTags[$key])
            if ($comparison.state -ne 'match') {
                $compatibilityResourceDriftCount++
                break
            }
        }
    }

    return [pscustomobject] [ordered]@{
        hasDrift = ($hasGroupDrift -or $resourceDriftCount -gt 0)
        required = [pscustomobject] [ordered]@{
            group = [pscustomobject] $groupDrift
            resourceDriftCount = $resourceDriftCount
        }
        compatibility = [pscustomobject] [ordered]@{
            group = [pscustomobject] $compatibilityDrift
            resourceDriftCount = $compatibilityResourceDriftCount
        }
        resourceDriftCount = $resourceDriftCount
    }
}

function Get-ProvenanceTagDrift {
    param(
        [Parameter(Mandatory)] $Environment,
        [Parameter(Mandatory)] $Group,
        [Parameter(Mandatory)][AllowEmptyCollection()][array] $Resources
    )

    $provenance = Get-PropertyValue -InputObject $Environment -Names @('provenance')
    $status = [string] $provenance.status
    if ($status -ne 'verified') {
        return [pscustomobject] [ordered]@{
            provenanceStatus = $status
            evaluation = 'notEvaluated'
            reason = [string] $provenance.reason
            group = $null
            resourceDriftCount = $null
            unclassifiedResourceCount = $null
            hasDrift = $false
        }
    }

    $expected = [ordered]@{
        'azd-source-revision' = ([string] $Environment.sourceRevision).ToLowerInvariant()
        'azd-deployment-id' = ([string] $provenance.deploymentId).ToLowerInvariant()
        'azd-last-successful-deployment' = [string] $provenance.lastSuccessfulDeploymentAt
    }
    if ([string] $provenance.componentLockStatus -eq 'verified') {
        $expected['azd-component-lock-sha256'] = ([string] $provenance.componentLockSha256).ToLowerInvariant()
    }

    $groupTags = Get-TagMap -InputObject $Group
    $groupDrift = [ordered]@{}
    $hasGroupDrift = $false
    foreach ($key in $expected.Keys) {
        $comparison = Compare-Tag -Tags $groupTags -Key ([string] $key) -Expected ([string] $expected[$key])
        $groupDrift[$key] = $comparison
        if ($comparison.state -ne 'match') { $hasGroupDrift = $true }
    }

    $resourceDriftCount = 0
    $unclassifiedResourceCount = 0
    foreach ($resource in $Resources) {
        $tagProperty = Get-PropertyValue -InputObject $resource -Names @('tags')
        if ($null -eq $tagProperty) {
            $unclassifiedResourceCount++
            continue
        }
        $tags = Get-TagMap -InputObject $resource
        foreach ($key in $expected.Keys) {
            $comparison = Compare-Tag -Tags $tags -Key ([string] $key) -Expected ([string] $expected[$key])
            if ($comparison.state -ne 'match') {
                $resourceDriftCount++
                break
            }
        }
    }

    return [pscustomobject] [ordered]@{
        provenanceStatus = $status
        evaluation = if ($unclassifiedResourceCount -gt 0) { 'partial' } else { 'complete' }
        reason = [string] $provenance.reason
        group = [pscustomobject] $groupDrift
        resourceDriftCount = $resourceDriftCount
        unclassifiedResourceCount = $unclassifiedResourceCount
        hasDrift = ($hasGroupDrift -or $resourceDriftCount -gt 0)
    }
}

if (-not (Test-Path -LiteralPath $schemaPath -PathType Leaf)) {
    throw 'The lab environment schema is unavailable.'
}
$registryFile = $null
try {
    $registryFile = Get-Item -LiteralPath $RegistryPath -ErrorAction Stop
}
catch {
    throw 'RegistryPath must reference an existing readable registry file.'
}
$registryFullPath = $registryFile.FullName
if ($registryFile.Length -gt $maxInputBytes) {
    throw 'The lab environment registry exceeds the bounded input limit.'
}

$outputFullPath = $null
if (-not [string]::IsNullOrWhiteSpace($OutputPath)) {
    try {
        $outputFullPath = [System.IO.Path]::GetFullPath($OutputPath)
        if ([System.StringComparer]::OrdinalIgnoreCase.Equals($outputFullPath, $registryFullPath)) {
            throw 'OutputPath must not overwrite the registry.'
        }
        if (Test-Path -LiteralPath $outputFullPath) {
            throw 'OutputPath must name a new file.'
        }
    }
    catch {
        if ($_.Exception.Message -like 'OutputPath must *') { throw }
        throw 'OutputPath is not a valid new file path.'
    }
}

try {
    $registryRaw = Get-Content -LiteralPath $registryFullPath -Raw -ErrorAction Stop
}
catch {
    throw 'The lab environment registry could not be read.'
}
try {
    $registryValid = $registryRaw | Test-Json -SchemaFile $schemaPath -ErrorAction Stop
}
catch {
    throw 'The lab environment registry failed schema validation.'
}
if (-not $registryValid) {
    throw 'The lab environment registry does not satisfy its schema.'
}
try {
    $registry = $registryRaw | ConvertFrom-Json -DateKind String -ErrorAction Stop
}
catch {
    throw 'The lab environment registry JSON could not be parsed.'
}

$subscriptionIds = @($registry.subscriptions | ForEach-Object { ([string] $_).ToLowerInvariant() })
$targetSubscriptionId = ([string] $registry.targetSubscriptionId).ToLowerInvariant()
if (@($subscriptionIds | Group-Object | Where-Object Count -gt 1).Count -gt 0) {
    throw 'The lab registry contains duplicate subscriptions.'
}
if ($targetSubscriptionId -notin $subscriptionIds) {
    throw 'The target subscription must appear in the subscription list.'
}
$solutionIds = @($registry.solutions | ForEach-Object { [string] $_.id })
if (@($solutionIds | Group-Object | Where-Object Count -gt 1).Count -gt 0) {
    throw 'The lab environment registry contains duplicate solution IDs.'
}
$subscriptionPolicies = if ($registry.PSObject.Properties.Name -contains 'subscriptionPolicies') { @($registry.subscriptionPolicies) } else { @() }
$policyIds = @($subscriptionPolicies | ForEach-Object { ([string] $_.subscriptionId).ToLowerInvariant() })
if (@($policyIds | Group-Object | Where-Object Count -gt 1).Count -gt 0) {
    throw 'The lab registry contains duplicate subscription policies.'
}
foreach ($policy in $subscriptionPolicies) {
    $policySubscriptionId = ([string] $policy.subscriptionId).ToLowerInvariant()
    if ($policySubscriptionId -notin $subscriptionIds) {
        throw 'A subscription policy references an undeclared subscription.'
    }
    try {
        $monthlyCredit = [decimal] $policy.monthlyCreditUSD
        $budgetAmount = [decimal] $policy.budgetAmountUSD
        $planningCeiling = [decimal] $policy.planningCeilingUSD
    }
    catch {
        throw 'A subscription policy contains an invalid amount.'
    }
    if ($monthlyCredit -le 0 -or $budgetAmount -le 0 -or $planningCeiling -le 0) {
        throw 'Subscription policy amounts must be positive.'
    }
    if ($planningCeiling -gt $monthlyCredit) {
        throw 'A subscription policy planning ceiling cannot exceed monthly credit.'
    }
}

if (-not (Test-Path -LiteralPath $InventoryDirectory -PathType Container)) {
    throw 'The inventory directory is missing.'
}

$accountValidation = [ordered]@{
    status = 'pending'
    expectedTenantId = [string] $registry.tenantId
    subscriptions = @()
}
$inventoryBySubscription = @{}
$findings = [System.Collections.Generic.List[string]]::new()

try {
    $accounts = Read-InventoryArray -Path (Join-Path $InventoryDirectory 'accounts.json')
    foreach ($account in $accounts) {
        foreach ($key in @('id', 'tenantId')) {
            $value = Get-PropertyValue -InputObject $account -Names @($key)
            if ($value -isnot [string] -or $value -notmatch '^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$') {
                throw 'Invalid account scope.'
            }
        }
    }
}
catch {
    $accounts = @()
    $findings.Add('inventoryInvalid:accounts')
}
foreach ($subscriptionId in $subscriptionIds) {
    $accountMatches = @($accounts | Where-Object { ([string] $_.id).ToLowerInvariant() -ceq $subscriptionId })
    $tenantMatches = @($accountMatches | Where-Object { [string] $_.tenantId -ieq [string] $registry.tenantId })
    $entryStatus = if ($tenantMatches.Count -gt 0 -and $tenantMatches.Count -eq $accountMatches.Count) { 'validated' } elseif ($accountMatches.Count -gt 0) { 'tenant-mismatch' } else { 'subscription-unavailable' }
    $accountValidation.subscriptions += [pscustomobject] [ordered]@{
        subscriptionId = $subscriptionId
        status = $entryStatus
    }
    if ($entryStatus -ne 'validated') { $findings.Add("accountValidation:${entryStatus}:$subscriptionId") }
    $inventoryBySubscription[$subscriptionId] = [ordered]@{
        accountStatus = $entryStatus
        groups = if ($entryStatus -eq 'validated') { $null } else { [pscustomobject]@{ status = 'failed'; data = @(); finding = 'accountValidationFailed' } }
        resources = if ($entryStatus -eq 'validated') { $null } else { [pscustomobject]@{ status = 'failed'; data = @(); finding = 'accountValidationFailed' } }
        contradictedGroups = @{}
        canClassify = $false
    }
}
if (@($accountValidation.subscriptions | Where-Object status -eq 'validated').Count -eq $subscriptionIds.Count) {
    $accountValidation.status = 'validated'
}
else {
    $accountValidation.status = 'failed'
}
foreach ($subscriptionId in $subscriptionIds) {
    if ($null -eq $inventoryBySubscription[$subscriptionId].groups) {
        $inventoryBySubscription[$subscriptionId].groups = Get-InventoryResult -SubscriptionId $subscriptionId -Kind groups
    }
    if ($null -eq $inventoryBySubscription[$subscriptionId].resources) {
        $inventoryBySubscription[$subscriptionId].resources = Get-InventoryResult -SubscriptionId $subscriptionId -Kind resources
    }
    foreach ($result in @($inventoryBySubscription[$subscriptionId].groups, $inventoryBySubscription[$subscriptionId].resources)) {
        if ($result.status -ne 'complete' -and $result.finding) { $findings.Add("$($result.finding):$subscriptionId") }
    }
    $inventory = $inventoryBySubscription[$subscriptionId]
    if ($inventory.groups.status -eq 'complete' -and $inventory.resources.status -eq 'complete') {
        $inventoryGroupNames = @{}
        foreach ($group in @($inventory.groups.data)) {
            $groupName = [string] (Get-PropertyValue -InputObject $group -Names @('name'))
            if ($groupName) { $inventoryGroupNames[$groupName] = $true }
        }
        foreach ($resource in @($inventory.resources.data)) {
            $resourceGroup = Get-ResourceGroupName -InputObject $resource
            if (-not [string]::IsNullOrWhiteSpace([string] $resourceGroup) -and -not $inventoryGroupNames.ContainsKey([string] $resourceGroup)) {
                $inventory.contradictedGroups[$resourceGroup] = $true
            }
        }
        $inventory.canClassify = $inventory.contradictedGroups.Count -eq 0
        if (-not $inventory.canClassify) {
            $findings.Add('inventoryInconsistent:resourceGroupMissingFromGroupInventory')
        }
    }
}

$expectedGroupsBySubscription = @{}
foreach ($subscriptionId in $subscriptionIds) { $expectedGroupsBySubscription[$subscriptionId] = @{} }
$solutionReports = [System.Collections.Generic.List[object]]::new()
$unmappedGroups = [System.Collections.Generic.List[object]]::new()
$unmappedResources = [System.Collections.Generic.List[object]]::new()
$trackedResourceCount = 0
$untrackedResourceCount = 0
$unknownCoverage = $false
$lifecycleByGroup = if ($LifecycleEvidencePath) {
    try { Read-LifecycleEvidence -Path $LifecycleEvidencePath -TenantId $registry.tenantId -SubscriptionIds $subscriptionIds }
    catch { throw 'The lifecycle evidence is invalid or cannot be read for the selected registry.' }
}

foreach ($solution in @($registry.solutions)) {
    $environmentReports = [System.Collections.Generic.List[object]]::new()
    foreach ($environment in @($solution.environments)) {
        $subscriptionId = ([string] $environment.subscriptionId).ToLowerInvariant()
        $expectedResourceGroup = [string] $environment.resourceGroup
        $expectedTags = Get-ExpectedTagMap -Solution $solution -Environment $environment
        $subscriptionKnown = $subscriptionId -in $subscriptionIds
        if ($subscriptionKnown -and $expectedResourceGroup) {
            if ($expectedGroupsBySubscription[$subscriptionId].ContainsKey($expectedResourceGroup)) {
                throw 'Duplicate resource group mapping within a subscription.'
            }
            $expectedGroupsBySubscription[$subscriptionId][$expectedResourceGroup] = $true
        }
        $inventory = if ($subscriptionKnown) { $inventoryBySubscription[$subscriptionId] } else { $null }
        $groupResult = if ($null -ne $inventory) { $inventory.groups } else { [pscustomobject]@{ status = 'failed'; data = @(); finding = 'subscriptionNotDeclared' } }
        $resourceResult = if ($null -ne $inventory) { $inventory.resources } else { [pscustomobject]@{ status = 'failed'; data = @(); finding = 'subscriptionNotDeclared' } }
        $group = @($groupResult.data | Where-Object { [string] (Get-PropertyValue -InputObject $_ -Names @('name')) -ieq $expectedResourceGroup }) | Select-Object -First 1
        $resources = @($resourceResult.data | Where-Object { (Get-ResourceGroupName -InputObject $_) -ieq $expectedResourceGroup })
        $coverageStatus = if (-not $subscriptionKnown -or $inventory.contradictedGroups.ContainsKey($expectedResourceGroup) -or $groupResult.status -eq 'failed' -or $resourceResult.status -eq 'failed') {
            'failed'
        }
        elseif ($groupResult.status -ne 'complete' -or $resourceResult.status -ne 'complete') {
            'unknown'
        }
        else {
            'complete'
        }
        if ($coverageStatus -ne 'complete') { $unknownCoverage = $true }
        $deployableKind = if ($solution.PSObject.Properties.Name -contains 'deployableKind') { [string] $solution.deployableKind } else { 'azure' }
        $presence = if (-not $subscriptionKnown) { 'unmapped' } elseif ([string]::IsNullOrWhiteSpace($expectedResourceGroup)) { if ($deployableKind -eq 'tenant') { 'tenant-only' } else { 'unmapped' } } elseif ($coverageStatus -ne 'complete') { 'unknown' } elseif ($null -ne $group) { 'present' } else { 'missing' }
        $resourceCount = if ($coverageStatus -eq 'complete' -and -not [string]::IsNullOrWhiteSpace($expectedResourceGroup)) { $resources.Count } else { $null }
        $tagDrift = if ($null -ne $group -and $resourceResult.status -eq 'complete') { Get-TagDrift -ExpectedTags $expectedTags -Group $group -Resources $resourceResult.data -ResourceGroup $expectedResourceGroup } else { $null }
        $provenance = Get-PropertyValue -InputObject $environment -Names @('provenance')
        if ($null -ne $provenance -and $coverageStatus -eq 'complete' -and $presence -eq 'present') {
            $provenanceTagDrift = Get-ProvenanceTagDrift -Environment $environment -Group $group -Resources $resources
            $tagDrift | Add-Member -NotePropertyName provenance -NotePropertyValue $provenanceTagDrift
            $tagDrift.hasDrift = [bool] ($tagDrift.hasDrift -or $provenanceTagDrift.hasDrift)
        }
        $rowTracked = if ($null -ne $resourceCount) { $resourceCount } else { $null }
        $rowUntracked = if ($null -ne $rowTracked) { 0 } else { $null }
        if ($null -ne $rowTracked) { $trackedResourceCount += $rowTracked }
        $environmentReport = [ordered]@{
            name = [string] $environment.name
            subscriptionId = $subscriptionId
            resourceGroup = if ($expectedResourceGroup) { $expectedResourceGroup } else { $null }
            sourceRevision = $environment.sourceRevision
            validationStatus = [string] $environment.validationStatus
            tenantObjectsTracked = [bool] $environment.tenantObjectsTracked
            coverageStatus = $coverageStatus
            presence = $presence
            resourceCount = $resourceCount
            trackedResourceCount = $rowTracked
            untrackedResourceCount = $rowUntracked
            tagDrift = $tagDrift
        }
        if ($null -ne $provenance) { $environmentReport.provenance = $provenance }
        if ($LifecycleEvidencePath -and $subscriptionKnown -and $expectedResourceGroup) {
            $groupId = "/subscriptions/$subscriptionId/resourceGroups/$expectedResourceGroup"
            $evidence = $lifecycleByGroup[$groupId]
            if ($evidence -and (-not [object]::Equals($evidence.solutionId, $solution.id) -or
                -not [object]::Equals($evidence.environmentName, $environment.name))) {
                throw 'Lifecycle evidence does not match the registry solution and environment.'
            }
            $validatedEvidence = if ($inventory.accountStatus -eq 'validated') { $evidence } else { $null }
            $environmentReport.lifecycleEvidence = Get-LifecycleEvidenceStatus -Entry $validatedEvidence -SourceRevision $environment.sourceRevision -Presence $presence
            $lifecycleByGroup.Remove($groupId)
        }
        $environmentReports.Add([pscustomobject] $environmentReport)
    }
    $solutionReports.Add([pscustomobject] [ordered]@{
            id = [string] $solution.id
            repository = [string] $solution.repository
            desiredEnvironment = [string] $solution.desiredEnvironment
            desiredResourceGroup = if ($solution.PSObject.Properties.Name -contains 'desiredResourceGroup' -and $null -ne $solution.desiredResourceGroup) { [string] $solution.desiredResourceGroup } else { $null }
            deployableKind = if ($solution.PSObject.Properties.Name -contains 'deployableKind') { [string] $solution.deployableKind } else { $null }
            environments = @($environmentReports)
        })
}

if ($LifecycleEvidencePath -and $lifecycleByGroup.Count) {
    throw 'Lifecycle evidence contains a resource group without an exact registry mapping.'
}

foreach ($subscriptionId in $subscriptionIds) {
    $inventory = $inventoryBySubscription[$subscriptionId]
    if (-not $inventory.canClassify) { continue }
    foreach ($group in @($inventory.groups.data)) {
        $groupName = [string] (Get-PropertyValue -InputObject $group -Names @('name'))
        if (-not $expectedGroupsBySubscription[$subscriptionId].ContainsKey($groupName)) {
            $groupResources = @($inventory.resources.data | Where-Object { (Get-ResourceGroupName -InputObject $_) -ieq $groupName })
            $unmappedGroups.Add([pscustomobject] [ordered]@{
                    name = $groupName
                    subscriptionId = $subscriptionId
                    presence = 'unmapped'
                    resourceCount = $groupResources.Count
                })
            $untrackedResourceCount += $groupResources.Count
            foreach ($resource in $groupResources) {
                $unmappedResources.Add([pscustomobject] [ordered]@{
                        name = [string] (Get-PropertyValue -InputObject $resource -Names @('name'))
                        id = [string] (Get-PropertyValue -InputObject $resource -Names @('id'))
                        subscriptionId = $subscriptionId
                        resourceGroup = $groupName
                    })
            }
        }
    }
}

$subscriptionReports = @(
    foreach ($subscriptionId in $subscriptionIds) {
        $inventory = $inventoryBySubscription[$subscriptionId]
        [pscustomobject] [ordered]@{
            subscriptionId = $subscriptionId
            accountStatus = [string] $inventory.accountStatus
            groupsStatus = [string] $inventory.groups.status
            resourcesStatus = [string] $inventory.resources.status
            groupCount = if ($inventory.groups.status -eq 'complete') { @($inventory.groups.data).Count } else { $null }
            resourceCount = if ($inventory.resources.status -eq 'complete') { @($inventory.resources.data).Count } else { $null }
            extraGroupCount = if ($inventory.canClassify) { @($unmappedGroups | Where-Object subscriptionId -eq $subscriptionId).Count } else { $null }
            unmappedResourceCount = if ($inventory.canClassify) { @($unmappedResources | Where-Object subscriptionId -eq $subscriptionId).Count } else { $null }
        }
    }
)

$inventoryFailed = @($subscriptionReports | Where-Object { $_.groupsStatus -eq 'failed' -or $_.resourcesStatus -eq 'failed' }).Count -gt 0
$inventoryUnknown = @($subscriptionReports | Where-Object { $_.groupsStatus -eq 'unknown' -or $_.resourcesStatus -eq 'unknown' }).Count -gt 0
$coverage = if ($inventoryFailed -or ($findings | Where-Object { $_ -like 'inventoryInvalid:*' -or $_ -like 'inventoryInconsistent:*' -or $_ -like 'accountValidation:*' -or $_ -like 'subscriptionNotDeclared:*' })) { 'failed' } elseif ($unknownCoverage -or $inventoryUnknown) { 'unknown' } else { 'complete' }
$report = [pscustomobject] [ordered]@{
    schemaVersion = '1.0'
    generatedAtUtc = [DateTime]::UtcNow.ToString('o')
    tenantId = [string] $registry.tenantId
    targetSubscriptionId = $targetSubscriptionId
    inventoryMode = 'fixture'
    coverage = $coverage
    subscriptionPolicyStatus = 'planned-only'
    subscriptionPolicies = @($subscriptionPolicies)
    accountValidation = [pscustomobject] $accountValidation
    subscriptions = $subscriptionReports
    solutions = @($solutionReports)
    extraGroups = @($unmappedGroups)
    unmappedResources = @($unmappedResources)
    trackedResourceCount = if ($coverage -eq 'complete') { $trackedResourceCount } else { $null }
    untrackedResourceCount = if ($coverage -eq 'complete') { $untrackedResourceCount } else { $null }
    findings = @($findings | Select-Object -Unique)
}

if ($OutputPath) {
    $outputParent = Split-Path -Parent $outputFullPath
    if (-not (Test-Path -LiteralPath $outputParent -PathType Container)) {
        New-Item -ItemType Directory -Path $outputParent -Force | Out-Null
    }
    $reportBytes = [System.Text.UTF8Encoding]::new($false).GetBytes(($report | ConvertTo-Json -Depth 20) + [Environment]::NewLine)
    try {
        $stream = [System.IO.File]::Open($outputFullPath, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write)
        try {
            $stream.Write($reportBytes, 0, $reportBytes.Length)
        }
        finally {
            $stream.Dispose()
        }
    }
    catch {
        throw 'The status report could not be written to a new output file.'
    }
}

if ($coverage -ne 'complete') {
    throw "Lab environment status coverage is $coverage."
}

if ($AsJson) { $report | ConvertTo-Json -Depth 20 }
else { $report }
