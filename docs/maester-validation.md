# Maester template validation

The four Maester templates are independently deployable consumers of the same
vendored components. Validate them in layers so a passing unit test or GitHub
workflow is not mistaken for proof that the deployed service, tenant boundary,
or teardown behavior works.

Use PowerShell 7.6 or later with Pester 6.2 or later. Import that Pester version
explicitly before running the checks below:

```powershell
Import-Module Pester -MinimumVersion 6.2.0 -Force
```

## Validation layers

Run these checks from each consumer checkout:

```powershell
$referenceRoot = 'E:\azd-reference' # change this for your local checkout
Invoke-Pester -Path .\tests -CI
az bicep build --file .\infra\main.bicep --stdout | Out-Null
& (Join-Path $referenceRoot 'tooling/Test-AzdComponentDrift.ps1') -TargetPath (Get-Location)
```

Run the reference-repository suite separately:

```powershell
Invoke-Pester -Path (Join-Path $referenceRoot 'tests') -CI
```

The component lock must name an immutable version, source revision, and file
hashes. A clean local checkout, a successful CI workflow, and a successful
Bicep build are separate evidence from a live deployment.

## Live validation matrix

Use a disposable environment and resource group for every row. Record the
environment name, resource group, commit, component-lock versions, tenant,
subscription, and the provider-side run or report identifier.

| Template | Deployment evidence | Teardown evidence |
| --- | --- | --- |
| `azd-maester-functionapp` | HTTP health/result response, report blob, and summary output | Resource group, managed identity, and local azd environment are absent |
| `azd-maester-azureautomation` | Automation runbook reaches `Completed` and uploads a report | Resource group, managed identity, and local azd environment are absent |
| `azd-maester-containerappjob` | Container Apps Job execution reaches `Succeeded` and writes a report | Resource group, managed identity, and local azd environment are absent |
| `azd-maester-azuredevops` | Pipeline is created, runs on the selected branch, and reaches `succeeded` | Resource group, workload application, pipeline, service connection, owned repository, and local azd environment are absent; reused repositories remain |

## Disposable run sequence

Use the normal browser/WAM-backed Azure login or an already valid Azure CLI
session. Do not use device-code authentication. Select the tenant and
subscription explicitly, then use a unique environment name:

```powershell
$environment = 'live-maester-<shape>-<yyyymmdd>'
azd env new $environment --location eastus
azd env set AZURE_SUBSCRIPTION_ID '<subscription-id>'
azd up
```

Supply the template-specific values documented by that consumer before
`azd up`. For Azure DevOps, use the intended organization and project and a
unique repository name when testing repository creation. Keep any pre-existing
repository outside the disposable name so ownership behavior is observable.

After recording the success evidence, run teardown even when validation fails:

```powershell
azd down --environment $environment --force --purge --no-prompt
azd env remove $environment --force
```

Verify the exact resource group with `az group exists`, and query any provider
objects created outside the resource group by their recorded IDs or names. An
`azd down` warning is not a clean teardown: check the exact Azure DevOps
pipeline, service connection, repository, and workload application before
closing the run.

## Evidence and failure handling

Keep a short result record containing:

- the consumer commit and every locked component version;
- tenant, subscription, environment, and resource-group names;
- the HTTP response, job/run ID, pipeline URL, or report location;
- teardown command output and read-only absence checks; and
- any quota or propagation delay that affected the run.

Never record access tokens, client secrets, or full Graph responses. If a
provider resource remains, preserve its exact identifier and remove only the
disposable resource that belongs to the test. Re-run the read-only absence
checks after cleanup rather than treating a local environment removal as proof
that the cloud resource was deleted.

## Reproduce the standalone hook versions

Run `./tests/Test-MaesterHookHistory.ps1` from a full Reference clone. It
synchronizes each historical revision to an empty temporary directory, checks
drift and compares the exact file bytes and target mappings with the host
locks. It never runs the synchronized hooks.

| Host | Host revision | Hooks | Reference revision |
| --- | --- | --- | --- |
| Azure Automation | `e4bd215a102e4b3b17653a5186e9b9deaa4ee068` | 1.1.0 | `867ff96cf4fa2eff930ed5dedc46f9cb3b952047` |
| Function App | `c2d20692c784cd51159c181862fe8f7396383a1d` | 1.1.0 | `867ff96cf4fa2eff930ed5dedc46f9cb3b952047` |
| Container Apps Job | `c76303c177a3cbdc9616ce7777cc416803cc1ac4` | 3.2.0 | `7165cf937b625eefc4a48a9091baf56c8b820dae` |
| Azure DevOps | `072aed3a42699b3f4331a8db2b668d51642c7f1a` | 4.6.0 | `3d460b06a603b198772b55ee8626d4409c8efbec` |

Each fixture digest covers the corresponding `maester-azd-hooks` lock entries.
Join source path, target path and lowercase SHA-256 with tabs, end every row
with LF, sort rows ordinally and hash the concatenated UTF-8 bytes without a
BOM. Preserve these historical fixtures when adding another host version.

The older maintenance lines preserve host-specific permission and cleanup
contracts. Keep the current default component intact when merging their
history. Upgrades require independent host review. Reproducing a lock does
not authorize a deployment or establish [release acceptance](component-releases.md).

### Portfolio targets and release qualification

The portfolio targets the host contracts recorded in these standalone `main`
locks, checked on 2027-01-01 against Reference main
`94a5eee0479d1a7abc91506cca203e37cb7d8c6b`.

| Host | Observed main lock | Hook target | Locked Reference revision | Release evidence |
| --- | --- | --- | --- | --- |
| Azure Automation | [`b6946ce`](https://github.com/nathanmcnulty/azd-maester-azureautomation/blob/b6946ceea7db84890fd74153116058920d0d19db/azd-components.lock.json) | 1.1.0 | `867ff96cf4fa2eff930ed5dedc46f9cb3b952047` | Source-only |
| Function App | [`ac11a8b`](https://github.com/nathanmcnulty/azd-maester-functionapp/blob/ac11a8b154eba6ccbf956964eb31e466898f3700/azd-components.lock.json) | 1.1.0 | `867ff96cf4fa2eff930ed5dedc46f9cb3b952047` | Source-only |
| Container Apps Job | [`067e82b`](https://github.com/nathanmcnulty/azd-maester-containerappjob/blob/067e82b6d9b5da09cb5878e3cf105ccc6189200a/azd-components.lock.json) | 3.2.0 | `7165cf937b625eefc4a48a9091baf56c8b820dae` | Source-only |
| Azure DevOps | [`4a8ba4b`](https://github.com/nathanmcnulty/azd-maester-azuredevops/blob/4a8ba4b8aa5278b274f4a661aac7265cb683778a/azd-components.lock.json) | 4.6.0 | `40013324a7025303a1520da5bef07761f4329caf` | GitHub-verified signed tag and [successful attestation workflow](https://github.com/nathanmcnulty/azd-reference/actions/runs/52636481784) |

The three corrected targets replace obsolete 0.1.7 entries. The 1.1.0 and
3.2.0 source commits are ancestors of Reference main and reproduce their
host lock payloads. Their canonical release tags are absent. Matching locks
still report `installedReleaseTagMissing` with both installed and desired
tag findings. Strict drift audits fail, matching rows produce no update
candidate, and explicit update planning requires the missing tag. Release
readiness reports `acceptance: notChecked`.

The current publisher, `Publish-AzdComponentRelease.ps1`, requires a successful
`validate.yml` run from a push to `main` at the exact release commit. GitHub
returned no matching runs for either historical source commit. Both commits
are ineligible for signing through the current publisher.

To qualify these host contracts, prepare a separately reviewed patch for each
maintenance line. Review the manifest, target mappings and payload hashes for
each affected host. Land a release commit with the matching manifest and
obtain a successful `validate.yml` run on that exact `main` push before
using the [component release process](component-releases.md). Run
`Test-AzdReleaseIntegrity.ps1 -AcceptComponentRelease` with the exact tag,
reviewed commit and actual bundle before adoption. Missing evidence keeps the
release unqualified. Any consumer change requires its own review and validation
of that host's lifecycle, permissions and cleanup.
