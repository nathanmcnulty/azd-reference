# Backlog: nathanmcnulty/azd-reference

> Generated from `docs/backlog.json`. Edit the JSON source and regenerate this file.
> Standard: [azd agent backlog standard](https://github.com/nathanmcnulty/azd-reference/blob/main/standards/agent-backlogs.md). This link is review guidance, not a runtime dependency.

- **Schema version:** 1.0.0
- **Repository:** nathanmcnulty/azd-reference
- **Source revision:** `a09cac311aac7362f56d2a31833ed90ce5812649`
- **Captured:** 2026-10-07
- **Items:** 18

## REF-001: Reconcile this backlog with current source and active work

- **Kind:** discovery
- **Priority:** P1
- **Status:** done
- **Wave:** 0
- **Authorization:** local-only
- **Blocker:** _none_
- **Claim:** _none_

**Problem:**

Plans and implementation evidence are spread across files; the captured source can change while other tasks work.

**Scope:**

- docs/backlog.json
- docs/backlog.md
- Existing roadmap, execution status, open issues and pull requests &lpar;read-only&rpar;

**Acceptance:**

- Classify each candidate as implemented, still open, superseded or awaiting evidence; retain source links and reasons.
- Inspect dirty state, remotes, worktrees and local environment presence without reading secrets; avoid duplicate work with active owners.
- Resolve the actual offline validation commands and record exact current default-branch/working-tree provenance; do not copy historical live passes to newer code.

**Validation:**

- git status --short
- git remote -v
- git worktree list --porcelain
- Read the applicable instructions and validation workflow; read gh issue list and gh pr list for the named repository using nathanmcnulty. Do not create or modify issues/PRs.

**Dependencies:**

- _none_

**Components:**

- _none_

**Sources:**

- README.md

**Evidence:**

- 2026-10-04 reconciliation against current main 54a29a590c8b015f5becf7457407128e1b413835&colon; read-only issue/PR inventory found issues &num;2/&num;3/&num;4/&num;65 closed and no open PRs. REF-003/006/008 retain bounded completed evidence; REF-002 CI pilot, REF-004 Flex qualification, REF-005 permission/extraction metadata and REF-007 separately owned security components remain proposed.
- Inspected status, remotes, worktrees and environment-directory presence without reading secrets. Preserved active permission/component owner branches and all current-main governance/catalog changes; selected only 17 owned backlog/registry paths plus fixture-local signing guards in PortfolioStatus and PortfolioUpdate &lpar;19 paths total&rpar;.
- Resolved current .github/workflows/validate.yml commands. Syntax/PSScriptAnalyzer, component-version and skeleton drift/WhatIf, catalog 11 tests/build, Bicep compiled positive/negative assertions, 30-root/202-record backlog validation and generated Markdown check passed locally. Historical live passes remain bound to their original runtime files; no new deployment or release is claimed.

**Review and authorization note:**

Review REF-001 against the current repository state. Its status or authorization class is not eligible for an actionable generated handoff. Do not claim or execute it without explicit selection, satisfied dependencies, and every required authorization. Never interpret this generated view as approval.

## REF-008: Make disposable Git test fixtures independent of interactive signing settings

- **Kind:** maintenance
- **Priority:** P1
- **Status:** done
- **Wave:** 0
- **Authorization:** local-only
- **Blocker:** _none_
- **Claim:** _none_

**Problem:**

PR &num;66 closes issue &num;65 and isolates ComponentSync fixtures, but PortfolioStatus fixtures still inherit commit and tag signing settings. Complete that bounded fixture gap without changing host signing configuration. Full current-main suite additionally exposed the same inherited signed-tag failure in PortfolioUpdate fixtures.

**Scope:**

- tests/PortfolioStatus.Tests.ps1
- tests/PortfolioUpdate.Tests.ps1
- docs/backlog.json
- docs/backlog.md
- BACKLOG.md

**Acceptance:**

- Disable commit and tag signing only in disposable PortfolioStatus and PortfolioUpdate fixture repositories; preserve the merged ComponentSync fix and host configuration.
- The affected suites pass with inherited global signing enabled and an unusable signing key.
- Independent review confirms the exact source diff and current-main provenance before commit and push.

**Validation:**

- Run the affected PortfolioStatus/PortfolioUpdate suites with temporary GIT&lowbar;CONFIG&lowbar;GLOBAL enabling commit.gpgsign and tag.gpgsign and an unavailable key; restore the process environment afterward.
- Run PSScriptAnalyzer on the changed test file and git diff --check.
- Validate the full canonical backlog set and check the generated Markdown.

**Dependencies:**

- _none_

**Components:**

- _none_

**Sources:**

- https&colon;//github.com/nathanmcnulty/azd-reference/issues/65

**Evidence:**

- Fresh GitHub read&colon; issue &num;65 closed and PR &num;66 merged at 54a29a590c8b015f5becf7457407128e1b413835; its only source change is tests/ComponentSync.Tests.ps1. PortfolioStatus fixtures at that revision still inherit signing.
- Independent source review passed the exact eight-line fixture-local change at SHA-256 2f05eacd90a4447128ca40804422f2aae45a3a2c3608f6b85ca3233ac7f4034d, based on current main 54a29a590c8b015f5becf7457407128e1b413835.
- PortfolioStatus focused regression&colon; 12 passed, 0 failed in 214.14 seconds with a temporary global configuration enabling commit and tag signing and an unavailable signer/key. Process environment was restored and the temporary file removed; host configuration was not edited.
- PSScriptAnalyzer matches the two pre-existing Pester variable-scope warnings exactly, with zero new findings; git diff --check passed. Reviewed source integrated after canonical baseline parity check; preservation branch codex/portfolio-fixtures-backlog-20261003.
- 2026-10-04 current-main full suite&colon; 287 passed and five PortfolioUpdate cases failed because inherited tag signing required an editor and prevented disposable fixture tag creation. Added the same fixture-local signing guard to its two repositories; no host signing settings or product code changed.
- PortfolioUpdate signing regression&colon; 17/17 passed in 85.83 seconds under temporary global commit/tag signing enabled with an unavailable SSH key. The process environment was restored and the temporary configuration removed.
- Final PortfolioUpdate guard explicitly uses git config --local and checks each native exit code. Hostile-signing regression rerun&colon; 17/17 passed in 87.10 seconds.

**Review and authorization note:**

Review REF-008 against the current repository state. Its status or authorization class is not eligible for an actionable generated handoff. Do not claim or execute it without explicit selection, satisfied dependencies, and every required authorization. Never interpret this generated view as approval.

## REF-009: Preserve numeric HTML entities in generated backlog text

- **Kind:** maintenance
- **Priority:** P1
- **Status:** done
- **Wave:** 0
- **Authorization:** local-only
- **Blocker:** _none_
- **Claim:** _none_

**Problem:**

Escaping Markdown hash markers after HTML encoding corrupted apostrophes and encoded Unicode in generated review evidence.

**Scope:**

- tooling/Export-AzdBacklogMarkdown.ps1
- tests/Backlog.Tests.ps1
- Generated Auth Notifications and Sysmon backlog Markdown

**Acceptance:**

- Preserve HTML encoder-produced numeric entities while keeping literal Markdown and raw entity input inert.
- Apostrophes and Unicode round-trip correctly without activating links, images or HTML.
- Regenerate affected consumer views without changing canonical task JSON or runtime code.

**Validation:**

- Invoke-Pester ./tests/Backlog.Tests.ps1 -PassThru
- Invoke-ScriptAnalyzer -Path tooling/Export-AzdBacklogMarkdown.ps1
- Regenerate and check affected Markdown views; independently review their exact one-file diffs and unchanged JSON.

**Dependencies:**

- REF-003

**Components:**

- _none_

**Sources:**

- tooling/Export-AzdBacklogMarkdown.ps1
- tests/Backlog.Tests.ps1

**Evidence:**

- 2026-10-06 independent exact-source review passed base 06d22bcf, two-path tree 67b78e705b8764aaa662b9a7e5cf3ec96bb2f73c and patch SHA-256 a6b88ad073690f3405665d0c26f9e10958a3b6c0e699e016e07ce651e2deea6d. The literal hash escape now excludes numeric entities already produced by HtmlEncode.
- Focused regression passed 10/10 locally and independently; script analysis and diff checks passed. Tests cover apostrophes, Unicode, literal headings and raw entity text alongside existing hostile Markdown.
- Independent consumer review passed only docs/backlog.md changes&colon; one Auth Notifications entity and three Sysmon canary apostrophe entities. Canonical JSON and runtime source hashes are unchanged. Consumer publication results are recorded in docs/portfolio-execution.md.

**Review and authorization note:**

Review REF-009 against the current repository state. Its status or authorization class is not eligible for an actionable generated handoff. Do not claim or execute it without explicit selection, satisfied dependencies, and every required authorization. Never interpret this generated view as approval.

## REF-002: Pilot the shared backlog contract in repository validation

- **Kind:** maintenance
- **Priority:** P1
- **Status:** done
- **Wave:** 1
- **Authorization:** local-only
- **Blocker:** _none_
- **Claim:** _none_

**Problem:**

Backlog files need structural and dependency checks before agents can reliably select work.

**Scope:**

- standards/agent-backlogs.md
- schemas/backlog.schema.json
- tooling/Test-AzdBacklog.ps1
- tooling/Export-AzdBacklogMarkdown.ps1
- .github/workflows/validate.yml

**Acceptance:**

- Schema rejects missing acceptance, duplicate IDs, invalid states and unknown authorization classes.
- Semantic checks reject local/cross-repository cycles, unresolved dependency references, ready tasks with unmet dependencies, done without evidence, and claims without ownership.
- Markdown freshness check runs locally and can be added to normal CI after review; no required-check or catalog enforcement change.

**Validation:**

- Use the offline commands in the registered validation workflow; record the exact commands, revision and results before implementation is complete.
- Run focused tests for changed behavior from tests/; fixtures do not prove live-service or endpoint behavior.

**Dependencies:**

- _none_

**Components:**

- _none_

**Sources:**

- README.md
- .github/workflows/validate.yml

**Evidence:**

- Selected for this local reconciliation under the maintainer instruction to finish work not requiring judgment. The existing schema/semantic tools and ten regression tests enforce the bounded task contract and dependency/evidence/ownership checks.
- Added an ordinary step to the existing Windows/Linux validation job&colon; Test-AzdBacklog.ps1 and Export-AzdBacklogMarkdown.ps1 -Check. Both commands pass locally against the current repository; this adds no required check, catalog enforcement, runtime dependency, deployment or tenant action. Hosted validation is verified through the PR before main integration.

**Review and authorization note:**

Review REF-002 against the current repository state. Its status or authorization class is not eligible for an actionable generated handoff. Do not claim or execute it without explicit selection, satisfied dependencies, and every required authorization. Never interpret this generated view as approval.

## REF-003: Provide a read-only portfolio backlog report and local wave selector

- **Kind:** feature
- **Priority:** P1
- **Status:** done
- **Wave:** 1
- **Authorization:** local-only
- **Blocker:** _none_
- **Claim:** _none_

**Problem:**

The maintainer needs one aggregate view without maintaining a second copy of every task.

**Scope:**

- tooling/Get-AzdBacklogStatus.ps1
- tests/Backlog.Tests.ps1
- docs/portfolio-backlog.md

**Acceptance:**

- Aggregate declared repository-local backlogs into ordered rows by priority, wave, status, authorization and component task references; keep owning JSON as the only task database.
- ReadyOnly returns only ready/local-only tasks after validation of the full dependency set; PowerShell filtering selects waves without claims, scheduling or issue writes.
- Missing input paths, unresolved IDs, duplicate identities and invalid dependency states fail validation; source freshness is reviewed by the executing agent from recorded snapshot provenance.

**Validation:**

- Invoke-Pester ./tests/Backlog.Tests.ps1 -CI
- Pass the complete declared backlog paths to tooling/Test-AzdBacklog.ps1 and tooling/Get-AzdBacklogStatus.ps1; compare aggregate and ReadyOnly counts with canonical JSON.

**Dependencies:**

- _none_

**Components:**

- _none_

**Sources:**

- tooling/Get-AzdBacklogStatus.ps1
- tests/Backlog.Tests.ps1
- docs/portfolio-backlog.md

**Evidence:**

- 2026-10-03 local validation of the new tooling&colon; 31 declared backlog roots resolved; initial 175-row aggregate matched all canonical records; ReadyOnly returned 35 ready/local-only reconciliation tasks.
- Invoke-Pester tests/Backlog.Tests.ps1&colon; 10 passed, 0 failed. Full PSScriptAnalyzer across the three new tools&colon; no findings. No new hosted-CI run or release is claimed.

**Review and authorization note:**

Review REF-003 against the current repository state. Its status or authorization class is not eligible for an actionable generated handoff. Do not claim or execute it without explicit selection, satisfied dependencies, and every required authorization. Never interpret this generated view as approval.

## REF-004: Qualify identity-only Flex host storage before widening adoption

- **Kind:** discovery
- **Priority:** P1
- **Status:** proposed
- **Wave:** 1
- **Authorization:** local-only
- **Blocker:** _none_
- **Claim:** _none_

**Problem:**

The Flex host is a pilot; its existing storage credential boundary should be compared with identity-only consumers before reuse.

**Scope:**

- components/bicep/flex-scheduled-poller-host/
- tests/
- docs/component-candidates.md

**Acceptance:**

- Document exact host/deployment/checkpoint identity and RBAC boundaries; preserve portable solution-owned state and delivery.
- Pilot changes with at least two real consumer shapes; no runtime fetches or forced Log Analytics.
- Publish a reviewed immutable version only under separate release authorization; drifted consumer files are never overwritten.

**Validation:**

- Use the offline commands in the registered validation workflow; record the exact commands, revision and results before implementation is complete.
- Run focused tests for changed behavior from tests/; fixtures do not prove live-service or endpoint behavior.

**Dependencies:**

- _none_

**Components:**

- flex-scheduled-poller-host

**Sources:**

- docs/component-candidates.md
- components/bicep/flex-scheduled-poller-host/component.json

**Evidence:**

- 2026-10-11 source-only pilot0.2.0 adds opt-in identityOnlyStorage with compatibility defaultfalse, host Blob Data Owner scoped to the shared account, SystemAssignedIdentity deployment, actual service endpoint host settings and identity-only reserved-name filtering. Exact PIM4c6ddfdb1cc0d5f30c9cac817a259decd181cc31 and riskf8eda4504566e0521204fd884fd630c3a9910d24 wrapper/lock shapes preserve naming, settings, aliases, state and7/14day retention. Compiled two-shape assertions,13 security negatives,72 actual compiled predicate cases and default resource/settings parity are offline evidence only. Incremental ARM conditions do not delete existing roles&colon; adoption/rollback need separately reviewed exact role inventory/reconciliation, and fresh-shape proofs do not establish in-place migration. Full registered validation and independent review remain separate evidence gates; no tag, consumer adoption, native package/runtime/checkpoint or effective grant claim. REF-004 remains proposed with original acceptance and separate live/release gates preserved.
- 2026-10-18 native attempt against source3f88050332f9647da5e3bc8044f87cf2c7101c08 in explicitly guarded sub-mvp&colon; both fresh PIM/risk infrastructure shapes deployed with verified identity-only settings/roles, but each ZIP client exited3 after successful package upload, host-key failure and trigger-sync503; only platformWarmUp was indexed. Native Node/timer/state/restart qualification remains open, root cause unproven. Exact owned group, scoped role targets and active managed identities verified absent after cleanup; default/account/cloud unchanged. See docs/flex-native-validation-20261018.md. No release, consumer adoption, Graph collection or notification.

**Review and authorization note:**

Review REF-004 against the current repository state. Its status or authorization class is not eligible for an actionable generated handoff. Do not claim or execute it without explicit selection, satisfied dependencies, and every required authorization. Never interpret this generated view as approval.

## REF-006: Register existing Auth Notifications adoption and compare validation upgrades

- **Kind:** maintenance
- **Priority:** P1
- **Status:** done
- **Wave:** 1
- **Authorization:** local-only
- **Blocker:** _none_
- **Claim:** _none_

**Problem:**

Auth Notifications has a component lock but no central consumer entry; four consumers remain on deployment-validation 1.0.0 while the tracked manifest is 1.1.1.

**Scope:**

- portfolio/consumers.json
- docs/component-candidates.md
- Four consumer upgrade plans only
- nathanmcnulty/azd-auth-notifications/scripts/Test-Repository.ps1

**Acceptance:**

- Register Auth Notifications as existing adoption with its actual immutable pins and validation entry point.
- Prepare independent upgrade decisions for Auth Notifications, Device Notifications, Emergency Access and PIM; do not overwrite active vendor drift.
- Update stale candidate-document versions from manifest/lock evidence; keep pilot enforcement and deployments independent.

**Validation:**

- Invoke-Pester ./tests -CI; for disposable fixtures only, disable inherited Git commit/tag signing process-locally as recorded in the execution evidence.
- Invoke-Pester ./tests/Schema.Tests.ps1, ./tests/PortfolioStatus.Tests.ps1
- Run the static, catalog, component, skeleton and Bicep commands recorded in .github/workflows/validate.yml; the packet used local Bicep 0.46.1, while hosted CI pins 0.42.1.
- From Auth Notifications root&colon; pwsh -File ./scripts/Test-Repository.ps1

**Dependencies:**

- _none_

**Components:**

- deployment-validation
- notification-contracts

**Sources:**

- portfolio/consumers.json
- docs/component-candidates.md

**Evidence:**

- Selected for local implementation by maintainer instruction 2026-10-03&colon; coordinate backlog local-first with independent review and lab validation as needed; publication, enforcement and external delivery remain outside this code packet.
- Independently reviewed registry and consumer wrapper integrated into canonical checkouts 2026-10-03 after file/base drift checks. Independent wrapper execution&colon; 28/28 tests, build/typecheck, Bicep, PSSA; focused Schema/PortfolioStatus&colon; 47/47. Full clean reference suite still running; status remains in-progress until its result is captured.
- Final reference validation&colon; 282/282 Pester, syntax/PSScriptAnalyzer, catalog audit and 11/11 tests/build, component/skeleton drift and sync WhatIf, Bicep assertions, and diff check passed. Disposable Git fixture signing was disabled process-locally for known issue &num;65; product code unchanged. Independent review passed the exact reference diff 7d8ba38619aa85d454d8f14c39de21925b71e19e335b749ebfc336de9c27f256 and consumer wrapper SHA256 900d15e2760ed537c475c4a9d38ab3ecbefbf2e3e45487fd00690afdb9ad802b. Changes integrated locally; no release or merge is claimed.

**Review and authorization note:**

Review REF-006 against the current repository state. Its status or authorization class is not eligible for an actionable generated handoff. Do not claim or execute it without explicit selection, satisfied dependencies, and every required authorization. Never interpret this generated view as approval.

## REF-010: Qualify Intune Remediations 0.1.6 as a source-only pilot

- **Kind:** maintenance
- **Priority:** P1
- **Status:** done
- **Wave:** 1
- **Authorization:** local-only
- **Blocker:** _none_
- **Claim:** _none_

**Problem:**

The reviewed Intune publication/readback component remained only on preserved branch e5265492 and in two immutable staged consumer locks, so canonical source and tests were unavailable from main.

**Scope:**

- components/powershell/intune-remediations
- tests/IntuneRemediations.Tests.ps1
- Exact validation compatibility for the reviewed 0.1.6 bytes
- Source-only pilot documentation

**Acceptance:**

- Import the nine reviewed component/test paths from e5265492a949f2e111d3dac88d043b4f63175d3a without changing their blobs or reusing version 0.1.6 for different content.
- Cross-check the AV and Firewall immutable locks and vendored hashes without changing consumer files or pins.
- Keep every inherited analyzer finding bound to the exact module hash and finding tuple; changed, missing or additional findings fail validation.
- Retain pilot status and make no tag, release, deployment, authentication, grant, assignment or endpoint acceptance claim.

**Validation:**

- Invoke-Pester ./tests/IntuneRemediations.Tests.ps1 -PassThru
- Run the complete registered validation workflow locally, including PowerShell analysis, full Pester, catalog build, component/version/drift checks and Bicep assertions.
- Compare the exact e5265492 component sources with the AV and Firewall locks and vendored files on staging main fd1e708f26e01d7ccfc2d1fb1eaa0a6e80c99799.
- Independently review the exact source and final integration packets before commit and publication.

**Dependencies:**

- REF-005

**Components:**

- intune-remediations

**Sources:**

- standards/component-lifecycle.md
- components/powershell/intune-remediations/README.md
- https&colon;//github.com/nathanmcnulty/azd-reference/commit/e5265492a949f2e111d3dac88d043b4f63175d3a
- https&colon;//github.com/nathanmcnulty/azd-work-in-progress/tree/fd1e708f26e01d7ccfc2d1fb1eaa0a6e80c99799/azd-defender-av-exclusions
- https&colon;//github.com/nathanmcnulty/azd-work-in-progress/tree/fd1e708f26e01d7ccfc2d1fb1eaa0a6e80c99799/azd-defender-firewall

**Evidence:**

- The nine imported source/test paths match preserved revision e5265492a949f2e111d3dac88d043b4f63175d3a at the Git blob level. Focused PowerShell parsing and IntuneRemediations.Tests.ps1 passed 32/32; the complete registered local validation passed 333 Pester tests, exact PowerShell analysis, 11 catalog tests/build, component/version and skeleton lock/drift/sync checks, and all registered Bicep builds and positive/negative assertions.
- AV and Firewall each pin intune-remediations 0.1.6 to e5265492 with six managed files. All 12 lock hashes match both the imported source and current vendored files on staging main fd1e708f26e01d7ccfc2d1fb1eaa0a6e80c99799; neither consumer lock nor vendored file changes in this packet.
- AV publication, assignment and readback succeeded but the later SYSTEM result was visibility-blocked and value-free. Firewall produced a bounded 8-of-250 report with 242 omitted and a LocalOnly full artifact. These results qualify the transport boundary only; they do not prove inventory completeness, policy delivery, migration or enforcement acceptance.

**Review and authorization note:**

Review REF-010 against the current repository state. Its status or authorization class is not eligible for an actionable generated handoff. Do not claim or execute it without explicit selection, satisfied dependencies, and every required authorization. Never interpret this generated view as approval.

## REF-011: Qualify repaired security automation runtime and host as source-only pilots

- **Kind:** maintenance
- **Priority:** P1
- **Status:** done
- **Wave:** 1
- **Authorization:** local-only
- **Blocker:** _none_
- **Claim:** _none_

**Problem:**

The 20 reviewed host/runtime component and test paths remained only on preserved revision e5265492. Source review also found that runtime 0.1.6 accepted path-like Automation package blob values and would manage a hardened canonical schema under a reused version.

**Scope:**

- components/powershell/security-automation-runtime
- components/bicep/security-automation-host
- Four focused security automation test suites
- Source-only lifecycle and execution evidence

**Acceptance:**

- Import the 20 preserved component/test paths, retain security-automation-host 0.1.4, and advance the repaired runtime to 0.1.7.
- Require BundleBlob to equal the normalized BundleSha256 plus .zip as an exact lowercase SHA-256 leaf before temporary-file creation, token acquisition or package download.
- Retain the current hardened permission-requirements schema as managed runtime content without reusing runtime version 0.1.6.
- Assert compiled default-none, schedule/hash and Function/Automation/Logic App RBAC boundaries without claiming hosted execution or consumer adoption.
- Create no tag, release, deployment, identity, grant, schedule, consumer pin or cloud change.

**Validation:**

- Run SecurityAutomation, SecurityHooks, SecurityHostDiagnostics and SecurityPackage Pester suites.
- Run the complete registered Windows/Linux validation workflow locally, including exact PowerShell analysis, full Pester, catalog build, component/version/drift checks and Bicep assertions.
- Independently review the exact source/security and final integration packets before commit and publication.

**Dependencies:**

- REF-005

**Components:**

- security-automation-runtime
- security-automation-host

**Sources:**

- standards/component-lifecycle.md
- components/powershell/security-automation-runtime/README.md
- https&colon;//github.com/nathanmcnulty/azd-reference/commit/e5265492a949f2e111d3dac88d043b4f63175d3a

**Evidence:**

- The source packet starts from the 20 preserved e5265492 component/test paths. Runtime-only changes are the 0.1.7 version/changelog/migration note, exact pre-authentication package-leaf binding, regression fixtures and use of the current hardened managed schema; host implementation remains at 0.1.4.
- Traversal, encoded separator, backslash, mismatched hash, uppercase blob and final-newline package names are rejected before any identity token request or package download. An uppercase approved hash is normalized only for binding to its required lowercase blob leaf.
- Four focused suites pass 43/43. A preliminary full candidate passed 376/376 using an artifact-isolated Pester 5.7.1 after the shared CurrentUser module was replaced mid-run; after the final fixture-local signing guard, SecurityPackage passes 11/11 both normally and with hostile inherited signing configuration.
- Registered parsing and exact analysis, backlog/schema/generated-view checks, catalog audit plus 11 tests/build, component/version and skeleton lock/drift/sync checks, and all Bicep builds and positive/negative assertions pass. Compiled host assertions cover default none, schedule/hash gating and intended Function, Automation and Logic App role scopes. These offline results do not prove hosted startup, invocation, identity propagation, report durability, live schedule pause or teardown.
- PR &num;71 merged the exact independently reviewed tree as 1d126470ec0144820bd89e0eebb588cc183b6fbd. All five PR checks and post-main Windows/Linux validation plus CodeQL passed; the reviewed source branch remains preserved. No component tag or release was created.

**Review and authorization note:**

Review REF-011 against the current repository state. Its status or authorization class is not eligible for an actionable generated handoff. Do not claim or execute it without explicit selection, satisfied dependencies, and every required authorization. Never interpret this generated view as approval.

## REF-012: Validate optional Maester Web App security group IDs before persistence

- **Kind:** maintenance
- **Priority:** P1
- **Status:** done
- **Wave:** 1
- **Authorization:** local-only
- **Blocker:** _none_
- **Claim:** _none_

**Problem:**

The shared Maester wizard accepted any nonblank Web App security-group value and persisted settings before Bicep rejected malformed or nil object IDs. Consumer issue MADO-006 remains separate until a reviewed component revision is adopted there.

**Scope:**

- components/powershell/maester-azd-hooks/Maester-UpWizard.psm1
- components/powershell/maester-azd-hooks/component.json and CHANGELOG.md
- tests/MaesterHooks.Tests.ps1
- docs/backlog.json and generated docs/backlog.md

**Acceptance:**

- When INCLUDE&lowbar;WEB&lowbar;APP=true, reject blank, malformed and nil GUID values before the first azd environment write.
- Reprompt interactive users with security-group lookup instructions and the existing Include Web App opt-out; fail non-interactive runs with an actionable configuration error.
- Accept and canonically format valid GUIDs without querying or creating groups, changing Graph permissions, or claiming directory-object existence.
- Keep INCLUDE&lowbar;WEB&lowbar;APP=false optional and do not require or persist a security-group value.
- Advance the pilot component from 0.1.5 to 0.1.6 and retain consumer adoption as separate MADO-006 work.

**Validation:**

- Run the focused MaesterHooks Pester suite with task-local Pester 5.7.1.
- Run PowerShell parsing and the registered component-version guard against current main.
- Run the complete registered reference validation without replacing shared PowerShell modules.
- Independently review the exact source, test, component metadata and backlog diff before commit or publication.

**Dependencies:**

- REF-005

**Components:**

- maester-azd-hooks

**Sources:**

- https&colon;//github.com/nathanmcnulty/azd-maester/issues/14
- components/powershell/maester-azd-hooks/Maester-UpWizard.psm1

**Evidence:**

- At current main 75c5421c81c1bc762f197d5e112b86aa7615a810, Read-TextChoice accepts any nonblank cached or entered value and the wizard persists settings before provisioning validates the group identifier. The input path performs no group lookup or creation.
- The 0.1.6 candidate adds a Web App-specific reader without changing generic text prompts. Blank, malformed, nil and malformed legacy cached IDs fail before any Set-AzdEnvValueStrict call; valid input is normalized to GUID D format; an invalid interactive value reprompts with Microsoft Entra ID group navigation and the existing Include Web App opt-out; the disabled baseline neither validates nor persists a group.
- The complete registered local validation before the final guidance-only wording correction passed 383/383 Pester tests, exact PowerShell analysis, backlog/schema/generated-view checks, 11 catalog tests and build, the component-version guard, skeleton drift/sync checks, and all registered Bicep builds and positive/negative assertions. Artifact-isolated Pester output and log are retained under maester-webapp-group-validation-r4; the log SHA-256 is 35818d9a9b3f7f196cefc451f584ef7beb832e17386b995674a3c477b63d1c06.
- At the source-candidate freeze, after changing only the interactive navigation phrase from Identity to Microsoft Entra ID and its matching assertion, the final MaesterHooks suite passed 9/9; component parsing, exact analyzer policy, manifest schema and 0.1.5 to 0.1.6 version guard passed. The then-pending hosted validation still had to run the complete 383-test matrix on the final reviewed head.
- This format check does not query or create a group, prove directory-object existence, verify securityEnabled or membership access, change Graph permissions, or complete consumer MADO-006 adoption.
- PR &num;73 merged the exact independently reviewed source head fff57221c20c9a6d33c20dfc8964c857ec48aa10 as main a09cac311aac7362f56d2a31833ed90ce5812649, tree 3f559a800a31870a461b2168b3018554e26c7ccd. All five PR checks and post-main CodeQL 37675236902 plus Windows/Linux validation 37675236975 passed. Four later consumer packets adopted the immutable component; adoption does not prove a live directory group, deployment or permission grant.

**Review and authorization note:**

Review REF-012 against the current repository state. Its status or authorization class is not eligible for an actionable generated handoff. Do not claim or execute it without explicit selection, satisfied dependencies, and every required authorization. Never interpret this generated view as approval.

## REF-013: Align optional security automation hosts with PowerShell 7.6

- **Kind:** maintenance
- **Priority:** P1
- **Status:** done
- **Wave:** 1
- **Authorization:** local-only
- **Blocker:** _none_
- **Claim:** _none_

**Problem:**

Optional host templates still select PowerShell 7.4 despite the selected PowerShell 7.6+ baseline and review engines requiring that runtime.

**Scope:**

- components/bicep/security-automation-host
- tests/SecurityHostDiagnostics.Tests.ps1
- docs/

**Acceptance:**

- Select PowerShell 7.6 in Functions Flex and the Automation runtime used by Automation and Logic App modes; bind the runbook to its explicit 7.6 environment.
- Preserve the compute-free default, disabled scheduling, host identity and permission scopes, pilot lifecycle and existing retained environments.
- Record current primary platform support and exact compiled-source validation, keeping consumer adoption and native startup, execution, report, pause and teardown evidence separate.

**Validation:**

- Run compiled security-host contract tests on PowerShell 7.6+ with the pinned Bicep compiler.
- Run the registered reference tests, schema, component-version and generated-backlog checks.
- Review the exact source and hosted checks before committing, pushing and merging; do not deploy or enable schedules in this source-only task.

**Dependencies:**

- _none_

**Components:**

- security-automation-host

**Sources:**

- components/bicep/security-automation-host/component.json
- docs/security-automation-host-runtime.md
- https&colon;//learn.microsoft.com/en-us/azure/azure-functions/functions-reference-powershell
- https&colon;//learn.microsoft.com/en-us/azure/automation/automation-runbook-types

**Evidence:**

- Source candidate changes only the host runtime selections and named Automation environment, advances the pilot to 0.1.5 and checks the compiled Function/runtime/runbook contract. Microsoft primary documentation checked on 13 October 2026 lists PowerShell 7.6 for Functions Flex and Automation runtime environments. No consumer source, deployed host, permission grant, schedule, Graph access or native execution is changed or accepted by this candidate. The exact source commit 4a2c205ec6de08ad890f3eb9a1cb025232bf0bb8 passed independent source and published-head review. Hosted run 38366541096 passed the complete 386-test suite on both Windows and Linux with PowerShell 7.6.6, zero failures or skips, 11 catalog tests on each platform, exact PowerShell analysis, backlog and component-version checks, skeleton validation, all registered Bicep builds, and clean-checkout checks. All five PR checks passed. This completes the source runtime alignment only; the documentation completion change and final merged main still require their own review and hosted verification. Consumer adoption and native startup, execution, report, pause and teardown remain separate.

**Review and authorization note:**

Review REF-013 against the current repository state. Its status or authorization class is not eligible for an actionable generated handoff. Do not claim or execute it without explicit selection, satisfied dependencies, and every required authorization. Never interpret this generated view as approval.

## REF-017: Reject false-green validation and reconcile draft backlog IDs

- **Kind:** maintenance
- **Priority:** P1
- **Status:** done
- **Wave:** 1
- **Authorization:** local-only
- **Blocker:** _none_
- **Claim:** _none_

**Problem:**

Pester 6.2.0 can report Passed for an inconclusive-only run. The reference gate also accepts empty and all-skipped suites. Open drafts &num;93 and &num;101 claim REF-015 for different items.

**Scope:**

- .github/workflows/validate.yml
- README.md
- standards/agent-backlogs.md
- docs/backlog.json
- docs/backlog.md

**Acceptance:**

- Require passing cases and reject failed, inconclusive and unexecuted outcomes while preserving deliberate Windows skips for the Linux attestation fixture.
- Prove original/corrected actual workflow blocks against nonempty pass, inconclusive, mixed skip, all-skip, empty and failed fixtures.
- Audit current draft reservations and dependencies, document the REF-015 collision and reserve REF-018 for &num;93, and preserve historical receipts.

**Validation:**

- Use PowerShell 7.6+ and Pester 6.2.0 to execute the actual workflow Pester blocks against isolated outcome fixtures and inspect process exit codes.
- Inspect normal hosted validation for exact published Windows/Linux heads.
- Run ./tooling/Test-AzdBacklog.ps1 and ./tooling/Export-AzdBacklogMarkdown.ps1 -Check; inspect current dependency/reference mappings after ID reconciliation.

**Dependencies:**

- _none_

**Components:**

- _none_

**Sources:**

- .github/workflows/validate.yml
- standards/agent-backlogs.md
- https&colon;//github.com/nathanmcnulty/azd-reference/pull/93
- https&colon;//github.com/nathanmcnulty/azd-reference/pull/101
- https&colon;//github.com/nathanmcnulty/azd-reference/pull/103
- https&colon;//github.com/nathanmcnulty/azd-reference/pull/119
- https&colon;//github.com/nathanmcnulty/azd-reference/pull/130
- https&colon;//github.com/nathanmcnulty/azd-reference/issues/118

**Evidence:**

- Ran both workflow Pester blocks with Pester 6.2.0 against eight isolated suites. The corrected gate accepts passing and mixed pass/skip suites. Inconclusive-only, mixed pass/inconclusive, all-skipped, empty, assertion-failure and setup-failure suites all exit nonzero.
- Main at 49a7433 has REF-001 through REF-014. Alert-window draft &num;101 at 60ed027 uses REF-015 for Support a longer optional query window for delayed Automation diagnostics. Duration draft &num;103 at 11c13ed already uses REF-016 for Prevent Int32 overflow in shared validation durations.
- Draft &num;119 at f5f3e57 reserves REF-017 for validation integrity. Draft &num;130 at 141b158 inherits the same item from &num;119.
- Foundry draft &num;93 at 73bc0e4 also uses REF-015 for Qualify stateless Foundry and solution-owned security worker seams. REF-018 is reserved for that item, preserving the REF-015 alert-window assignment recorded in &num;118. The &num;93 item depends on REF-011 and REF-013, and the audited draft backlogs contain no dependency on the colliding ID. Apply the reassignment on &num;93 separately.

**Review and authorization note:**

Review REF-017 against the current repository state. Its status or authorization class is not eligible for an actionable generated handoff. Do not claim or execute it without explicit selection, satisfied dependencies, and every required authorization. Never interpret this generated view as approval.

## REF-005: Reconcile component candidates and permission-aware feature metadata

- **Kind:** maintenance
- **Priority:** P2
- **Status:** done
- **Wave:** 1
- **Authorization:** local-only
- **Blocker:** _none_
- **Claim:** _none_

**Problem:**

Candidate and optional-feature permission metadata were preserved on a separate Reference branch. Reconcile the finished metadata/tooling into main while keeping unqualified host/runtime and Teams extraction behind their existing gates.

**Scope:**

- docs/component-candidates.md
- docs/permission-comparison.md
- standards/permission-requirements.md
- schemas/permission-requirements.schema.json
- schemas/permission-solutions.schema.json
- portfolio/permission-solutions.json
- tooling/Get-AzdPermissionComparison.ps1
- tests/PermissionComparison.Tests.ps1
- skeleton/azd-permissions.json
- examples/deployment-check/azd-permissions.json
- README.md

**Acceptance:**

- Use component manifests and consumer locks as evidence; document stable, pilot and candidate status separately.
- Candidate Teams personal-bot and managed-connector components remain proposals until two consumers show delivery/lifecycle convergence.
- Optional features record only actual incremental permissions and known gaps; metadata never grants scopes or roles.

**Validation:**

- Invoke-Pester ./tests/PermissionComparison.Tests.ps1,./tests/Backlog.Tests.ps1 -PassThru
- Invoke-ScriptAnalyzer -Path tooling/Get-AzdPermissionComparison.ps1 -Settings ./PSScriptAnalyzerSettings.psd1
- Validate template manifests against schemas/permission-requirements.schema.json; inspect local default and explicitly selected feature comparisons without granting permissions.
- Run the registered Reference validation workflow, aggregate backlog schema/dependency checks and generated-view checks.

**Dependencies:**

- _none_

**Components:**

- _none_

**Sources:**

- docs/component-candidates.md
- portfolio/consumers.json
- https&colon;//github.com/nathanmcnulty/azd-reference/blob/8d33a9ccaf0e0298ccd112f82a63820999814b9b/standards/permission-requirements.md
- standards/permission-requirements.md
- tooling/Get-AzdPermissionComparison.ps1
- https&colon;//github.com/nathanmcnulty/azd-reference/commit/e5265492a949f2e111d3dac88d043b4f63175d3a

**Evidence:**

- Pre-follow-through baseline&colon; Component candidate versions and four consumer upgrade decisions reconciled under REF-006. Permission-aware optional-feature metadata and additional extraction qualification remain proposed; this broader record is not complete.
- Pre-follow-through baseline&colon; Current-main reconciliation&colon; permission tracking is separately owned branch work, not part of this backlog/tooling integration; its historical source is linked explicitly.
- 2026-10-06 narrow metadata convergence reconciles nine finished schema/standard/registry/tool/test/template/example paths from immutable branch e5265492a949f2e111d3dac88d043b4f63175d3a, with a current README guide link and four-newer-runner clarification. No security host/runtime or Intune component source, registration or release was imported. Current main manifests separately identify one stable, six pilot and one candidate component, with unchanged immutable consumer pins.
- Focused permission comparison and backlog regressions passed 19/19; permission tool script analysis and both template metadata schema checks passed. Local read-only comparisons of ASR with AV/Firewall yielded zero default runtime requirements and six explicitly selected optional runtime/discovery requirements, with all three inventories still partial and comparisonComplete=false. No authentication, tenant reads or grants ran from this tool. Exact tuples retain principal/phase/feature evidence; missing coverage never becomes a permission-free or least-privilege claim. Teams transport extraction and shared hosting remain evidence-gated proposals.
- Independent review required two bounded corrections before final acceptance&colon; both schemas and the contained-path guard reject colon-bearing NTFS alternate data stream paths; saved comparison JSON records enabled/excluded features and optional-union selection. Focused 19/19 regression checks cover rejected stream paths and reproducible feature selections. Documentation accurately describes registered local files, without claiming Git tracking. These corrections are separately reviewed with the final exact packet.
- Reference PR &num;73 merged the independently reviewed maester-azd-hooks 0.1.6 source as a09cac311aac7362f56d2a31833ed90ce5812649, tree 3f559a800a31870a461b2168b3018554e26c7ccd. The Web App group guard validates and normalizes GUID format before environment persistence; it does not query or create groups, prove directory-object properties, or change Graph permissions. The complete 383-test source matrix passed before the final guidance-only wording correction, followed by the exact final focused 9-test suite; all five PR checks and hosted Windows/Linux plus CodeQL on the final head passed. No tag or release was created.
- All four standalone hosts independently adopted maester-azd-hooks 0.1.6 from a09cac311aac7362f56d2a31833ed90ce5812649. Their 36 managed component files &lpar;32 hook files and four report-webapp files&rpar; match their locks; repository tests passed 48/43/42/39 for Azure Automation, Container App Job, Function App and Azure DevOps, with a separate nine-case suite against the actual Azure DevOps vendored bytes. Each host passed four PR checks plus post-main validation and CodeQL. The registry desired versions now reflect those reviewed immutable pins while report-webapp 0.1.1, host-specific runners and pilot catalog enforcement remain unchanged.
- Each host permission manifest remains partial and source-bound with 24 proven requirements&colon; eight Minimal application roles, eleven Extended additions, four deployment-operator delegated scopes used by the shared grant helper and optional Mail.Send. Azure RBAC, host-specific setup authority, Exchange, Teams, optional Azure/report-webapp operations and cleanup remain gaps. These records do not prove tenant consent or effective grants and no role or permission was added by this reconciliation.

**Review and authorization note:**

Review REF-005 against the current repository state. Its status or authorization class is not eligible for an actionable generated handoff. Do not claim or execute it without explicit selection, satisfied dependencies, and every required authorization. Never interpret this generated view as approval.

## REF-007: Review proposed security-automation host/runtime extraction boundaries

- **Kind:** discovery
- **Priority:** P2
- **Status:** done
- **Wave:** 1
- **Authorization:** local-only
- **Blocker:** _none_
- **Claim:** _none_

**Problem:**

The reviewed host/runtime pilots and immutable consumer adoption need an explicit extraction and isolation contract; source review must remain separate from release and enabled-host acceptance.

**Scope:**

- Proposed components/security-automation-host and security-automation-runtime
- docs/
- tests/

**Acceptance:**

- Coordinate with the active owner and inspect an exact finished diff; preserve their unrelated source and tests.
- Keep host-neutral engine logic separate from Function/Automation/Logic App adapters and preserve independently deployable consumers.
- Document identity, optional permission switches, state, failure and teardown isolation; no release or enabled-host acceptance from pilot source and lock status.

**Validation:**

- Use the offline commands in the registered validation workflow; record the exact commands, revision and results before implementation is complete.
- Run focused tests for changed behavior from tests/; fixtures do not prove live-service or endpoint behavior.

**Dependencies:**

- _none_

**Components:**

- security-automation-host
- security-automation-runtime

**Sources:**

- docs/component-candidates.md
- standards/component-lifecycle.md
- components/bicep/security-automation-host/component.json
- components/powershell/security-automation-runtime/component.json
- https&colon;//github.com/nathanmcnulty/azd-reference/commit/1d126470ec0144820bd89e0eebb588cc183b6fbd
- https&colon;//github.com/nathanmcnulty/azd-work-in-progress/commit/cd455be45e620cd07d662ac1bfa206094317e751

**Evidence:**

- At the initial 54a29a590c8b015f5becf7457407128e1b413835 baseline, main contained neither proposed security component. Historical branch manifests alone were evidence of separate owner work and did not establish implementation or adoption; REF-011 and the later four-consumer upgrade now supply the bounded source and immutable-lock evidence recorded below.
- 2026-10-07 source review found that runtime 0.1.6 accepted path-like Automation BundleBlob values before token acquisition and download. REF-011 imports the preserved source as a repaired 0.1.7 runtime plus unchanged host 0.1.4, while retaining current hardened managed schemas.
- At the initial four-consumer adoption, all four consumers independently preserve their solution-owned domains while pinning runtime 0.1.7 to canonical revision 1d126470ec0144820bd89e0eebb588cc183b6fbd. All 48 managed runtime targets match; host 0.1.4 and Intune 0.1.6 remain unchanged. The reviewed combined package binds four solutions, one source revision, one runtime revision and 123 declared file hashes.
- Historical aggregate branches, dirty quality lineages and other preserved working copies were intentionally not absorbed or mutated. Retained runtime 0.1.6 snapshots should not enable Automation or Logic App jobs before that lineage is selected and upgraded; new work should start from verified merged main. This source finding is not evidence of deployed exposure.
- At the earlier host 0.1.4 stage, offline fixtures covered package binding and compiled host/RBAC shape while Automation 7.4 binding and other native lifecycle gates remained unproven. The later host 0.1.5 source selects PowerShell 7.6. Function startup, Automation and Logic App invocation, identity propagation, report durability, live schedule pause, teardown and release tags remain separate gates; no lower-version compatibility work or testing is part of this reconciliation.
- Current source-bound reconciliation records host 0.1.5 at immutable revision 1f13ea06085fd1c7309a2b87601fd7dc5688355e and runtime 0.1.7 at 1d126470ec0144820bd89e0eebb588cc183b6fbd. docs/security-automation-host-runtime.md documents the engine/adapters contract, selected optional roles, solution-owned domain state, combined-host identity/process/container sharing, completion and failure boundaries, and deployment-owned teardown obligations. Exact independent documentation review passes all three original source-review criteria, with 258 protected tracked paths, the original acceptance and 13 other backlog items preserved. Fresh PowerShell 7.6.6 backlog schema/semantic, generated Markdown and diff checks pass. This completes local extraction review and does not establish release, enabled-host operation, effective permissions or live cleanup.

**Review and authorization note:**

Review REF-007 against the current repository state. Its status or authorization class is not eligible for an actionable generated handoff. Do not claim or execute it without explicit selection, satisfied dependencies, and every required authorization. Never interpret this generated view as approval.

## REF-014: Configure the dedicated read-only GitHub governance audit App

- **Kind:** maintenance
- **Priority:** P2
- **Status:** blocked
- **Wave:** 1
- **Authorization:** local-only
- **Blocker:** Owner-controlled dedicated App identity, selected repository installation and secure client-ID/private-key configuration are needed before this workflow can run.
- **Claim:** _none_

**Problem:**

The weekly governance audit stops before inspecting repositories because its dedicated GitHub App configuration is unavailable.

**Scope:**

- .github/workflows/github-governance-audit.yml
- docs/github-governance-audit.md
- portfolio/github-governance-repositories.json
- docs/backlog.json

**Acceptance:**

- Reconcile the intended dedicated read-only App and selected repository installation against the current governance registry; keep the write-capable portfolio publisher separate.
- Supply the owner-controlled client-ID variable and environment private-key secret through the secure credential setup; do not export credential values.
- Run the normal read-only workflow and independently review its complete report without changing rulesets, catalog enforcement or repository settings.

**Validation:**

- Verify configuration existence using name-only metadata checks.
- Verify the exact normal workflow source, terminal outcome and resulting audit report; a token-creation failure is not governance drift.

**Dependencies:**

- _none_

**Components:**

- _none_

**Sources:**

- docs/github-governance-audit.md
- .github/workflows/github-governance-audit.yml
- https&colon;//github.com/nathanmcnulty/azd-reference/issues/88

**Evidence:**

- Run 38265140194 on source 497f46740fcc310c8e7afb7e8cc84dee0a393883 failed at App token creation with an empty client-id before the audit ran. Fresh name-only checks on 13 October 2026 found no AZD&lowbar;GOVERNANCE&lowbar;APP&lowbar;CLIENT&lowbar;ID repository or environment variable and no AZD&lowbar;GOVERNANCE&lowbar;APP&lowbar;PRIVATE&lowbar;KEY secret in github-governance-audit. No credential value was read. Independent triage review passed, and open issue &num;88 preserves the owner setup dependency. No App, key, grant or governance setting was created or changed.

**Review and authorization note:**

Review REF-014 against the current repository state. Its status or authorization class is not eligible for an actionable generated handoff. Do not claim or execute it without explicit selection, satisfied dependencies, and every required authorization. Never interpret this generated view as approval.

## REF-016: Prevent Int32 overflow in shared validation durations

- **Kind:** maintenance
- **Priority:** P2
- **Status:** in-progress
- **Wave:** 1
- **Authorization:** local-only
- **Blocker:** _none_
- **Claim owner:** codex/root
- **Claim worktree:** C&colon;/azd-reconciliation-20261016/reference-duration-overflow
- **Claim base revision:** `2b2e784ba11822272c0e4b8389976f95afafa9b9`
- **Claim started:** 2026-10-16T03&colon;35&colon;01.3014966-07&colon;00

**Problem:**

Report duration calculation throws when elapsed milliseconds exceed Int32 range; date-dependent Maester evidence fixtures exposed the shared defect. Validation check output also narrows native stopwatch durations.

**Scope:**

- components/powershell/deployment-validation
- tests/DeploymentValidation.Tests.ps1
- docs/backlog.json
- docs/backlog.md
- tooling/Export-AzdBacklogMarkdown.ps1
- tests/Backlog.Tests.ps1

**Acceptance:**

- Keep check/report durations nonnegative Int64 values without changing public JSON fields, schema versions, outcome calculation, redaction or evidence binding.
- Prove reports started more than 24.85 days ago serialize and satisfy the existing schema, preserve their duration through JSON roundtrip and retain the existing zero-duration behavior for future starts.
- Prepare a compatible semantic patch with synchronized module/manifest versions and changelog; independently review and run registered validation on PowerShell 7.6+ and Pester 6.2.
- Keep component release, signed attestation and consumer adoption separate&colon; no tags, grants, cloud mutations or consumer lock/vendor changes are performed by this source fix.
- Preserve literal ISO claim timestamps during generated Markdown export, independent of culture/timezone; retain deterministic generation/check behavior.

**Validation:**

- Invoke-Pester ./tests/DeploymentValidation.Tests.ps1 with Pester 6.2.0 on PowerShell 7.6+.
- Run the complete registered reference suite, source analysis, backlog schema/render and canonical component-version checks; inspect hosted Windows/Linux checks before declaring validation complete.

**Dependencies:**

- _none_

**Components:**

- deployment-validation

**Sources:**

- https&colon;//github.com/nathanmcnulty/azd-reference/issues/102
- components/powershell/deployment-validation/CHANGELOG.md

**Evidence:**

- Source candidate based on main 2b2e784ba11822272c0e4b8389976f95afafa9b9 prepares deployment-validation 2.0.1. Focused 24/24 and full registered 421/421 local tests pass on PowerShell 7.6.6/Pester 6.2.0, with no failed/skipped/not-run cases. Regression coverage includes 30-day past/future cases, schema/JSON serialization and the actual check-result Int64 type; exact base source reproduces both overflow cases. Independent source review, parser, PSScriptAnalyzer 1.25.0, backlog schema/render and canonical version checks pass. Full hosted Windows/Linux checks must be retained for the published head before acceptance. No release, attestation, consumer adoption or cloud action occurred.
- The first hosted Windows/Linux run passed all 421 tests on each platform but failed generated-backlog parity because automatic JSON date conversion reformatted the active claim timestamp. The exporter now preserves JSON date text; a regression fails before the fix and all 11 backlog tests pass afterward, including two cultures, exact timestamp/offset preservation and generated-view check. Full hosted checks must pass on the corrected published head.
- Identifier reconciliation on 2026-10-18&colon; this later draft &lpar;&num;103, created 2026-10-16T10&colon;45&colon;51Z&rpar; previously used REF-015, already reserved by the optional alert-window task in earlier draft &num;101 &lpar;created 2026-10-16T06&colon;25&colon;33Z&rpar;. Duration work is now REF-016; REF-015 remains the alert-window task. Historical receipts remain unchanged and must be interpreted with their source commit and task title. No status, acceptance, authorization, dependency, claim or component bytes changed.

**Review and authorization note:**

Review REF-016 against the current repository state. Its status or authorization class is not eligible for an actionable generated handoff. Do not claim or execute it without explicit selection, satisfied dependencies, and every required authorization. Never interpret this generated view as approval.

## REF-015: Support a longer optional query window for delayed Automation diagnostics

- **Kind:** feature
- **Priority:** P1
- **Status:** done
- **Wave:** 2
- **Authorization:** local-only
- **Blocker:** _none_
- **Claim:** _none_

**Problem:**

Automation diagnostic records can arrive fifteen minutes after event time. A ten-minute query window with five-minute evaluation can miss delayed job failures.

**Scope:**

- components/bicep/azure-monitor-scheduled-query-notifications/
- docs/azure-monitor-scheduled-query-notifications.md
- tests/
- .github/workflows/validate.yml

**Acceptance:**

- Add optional PT30M while preserving the PT5M default, PT5M evaluation frequency, PT5M/PT10M consumer choices, mitigation, routing and dimensions.
- Version the compatible capability as pilot 0.2.0 and verify compiled Automation window flow plus unchanged PIM/risk fixture behavior and component synchronization.
- Record bounded native provider acceptance separately from release publication, notification delivery and deduplication guarantees.

**Validation:**

- Run focused Pester 6.2 component/synchronization tests, component version checks, backlog schema/generation and hosted repository validation on PowerShell 7.6+.
- Compile the actual Automation fixture and existing PIM/risk fixtures; run exact property-flow and negative assertions.
- Use only exact disposable lab resources and a zero-receiver action group for native provider validation, then verify cleanup.

**Dependencies:**

- _none_

**Components:**

- azure-monitor-scheduled-query-notifications

**Sources:**

- docs/azure-monitor-scheduled-query-notifications.md
- https&colon;//learn.microsoft.com/azure/automation/automation-manage-send-joblogs-log-analytics

**Evidence:**

- 2026-10-16 reviewed pilot 0.2.0 source at 2948cdbaf9497b69dd7b288b028b6b84dc2fb23b adds optional PT30M without changing PT5M default/frequency or existing PT5M/PT10M selections. Bicep 0.46.1 Automation compiled property-flow assertion and existing PIM/risk positive/negative assertions passed. Component version, synchronization, backlog schema/generation and independent source review passed. Hosted run 38861132106 passed 419/419 Pester 6.2 tests on each Windows/Linux runner, plus compiled fixtures and all five PR checks.
- The actual compiled Automation fixture deployed one PT30M failed-job rule against a fresh disposable workspace and zero-receiver action group. Provider receipt SHA256 1A7C82CE528EE20F91A18542098C1F0377EC4D4C2341287C1DF7CFB912948127 binds successful deployment and full rule-policy readback. Native diagnostic production-query proof SHA256 F1861605E27BE7C76EDD0A83EF47863B01E7FC125C7E9D9E82055685016F5EC5 and exact-rule/workspace Fired readback SHA256 67391C9820D523AE06F6449636CF3943E539B4803B0089704C86BFC80D122F2B qualify the bounded synthetic provider/evaluation path. Cleanup summary SHA256 FCF19876FC2C0C1CE30CDA19A15786FD04A7B624926DEC2E880DC77AA1F464E8 binds rule/action-group/workspace/account/group/MSI absence, no recoverable workspace tombstone, and unchanged default context. Azure executed 7.6.0-preview.5; stable/GA availability and production Exchange/Purview were not qualified. Recipient delivery and deduplication were not exercised. No tag release or stable promotion is claimed.

**Review and authorization note:**

Review REF-015 against the current repository state. Its status or authorization class is not eligible for an actionable generated handoff. Do not claim or execute it without explicit selection, satisfied dependencies, and every required authorization. Never interpret this generated view as approval.

## REF-018: Qualify stateless Foundry and solution-owned security worker seams

- **Kind:** feature
- **Priority:** P1
- **Status:** blocked
- **Wave:** 2
- **Authorization:** publication
- **Blocker:** Live Foundry Responses and runtime authorization remain unqualified. Worker-host composition and consumer registration require separate review and acceptance.
- **Claim:** _none_

**Problem:**

Exchange needs real deployable worker adapters and optional tool-free advisory inference without a second registry or broad runtime permission bundle.

**Scope:**

- components/powershell/foundry-stateless-agent
- docs/foundry-stateless-agent.md
- tests/FoundryStateless.Tests.ps1
- tests/FoundryCompiled.Tests.ps1
- tests/ComponentSync.Tests.ps1
- components/bicep/security-automation-host
- docs/exchange-component-composition.md
- portfolio/consumers.json
- portfolio/permission-solutions.json

**Acceptance:**

- Version additive worker parameters without changing existing consumer defaults or role scopes.
- Vendor the optional prompt-agent component by immutable revision and hashes; test readback, stateless exact-version invocation, output validation and drift.
- Keep staged Exchange registration pending until consumer adoption is reviewed; disclose separately required hosted/API/RBAC acceptance.

**Validation:**

- Run the synthetic Foundry and component synchronization tests with Pester 6.2.0.
- Compile Foundry Bicep with the pinned compiler and validate the compiled contract.
- Validate the backlog and generated Markdown.

**Dependencies:**

- REF-011
- REF-013

**Components:**

- foundry-stateless-agent
- security-automation-host

**Sources:**

- docs/foundry-stateless-agent.md
- https&colon;//github.com/nathanmcnulty/azd-reference/pull/93
- https&colon;//github.com/nathanmcnulty/azd-reference/issues/100
- https&colon;//github.com/nathanmcnulty/azd-reference/issues/126

**Evidence:**

- PR &num;93 recorded offline source, compiled Bicep and synchronization checks at 73bc0e45bf4341fbd72e02f4aab00f1541083a0e. The current-main slice carries the Foundry pilot only.

**Review and authorization note:**

Review REF-018 against the current repository state. Its status or authorization class is not eligible for an actionable generated handoff. Do not claim or execute it without explicit selection, satisfied dependencies, and every required authorization. Never interpret this generated view as approval.
