---
name: azd-maintain
description: Maintain the nathanmcnulty azd portfolio using Paseo, from a scoped change through pre-merge regression testing in the owner's lab. For maintainers, not customer deployments.
---

Work from the canonical solution on current origin/main in an isolated worktree. The portfolio directory contains separate repos. Prefer standalone solutions over retained Maester or WIP copies. Read the repo's operating instructions. Use the existing issue or PR for task state. Keep a single owner unless work can actually proceed independently.

Honor the scope already given. Don't ask again for routine steps covered by it. This skill grants no new authority. Use Paseo PR subscriptions for checks, and a short-lived heartbeat only for a delayed test that needs a return visit. Avoid polling or writing agent backlogs, review packets or success receipts.

Run the affected checks in the repository validation workflow. Check component locks before changing shared files. Edit canonical components in azd-reference, sync only intended consumers, and keep other versions pinned. Validate the standalone result after azd init. Keep deployment independent of Paseo.

## Pre-merge regression testing

For changes affecting deployed behavior, including dependencies and hooks, test the proposed revision on the lab side before merging. For documentation or tooling changes, exercise the affected output locally. Never run unreviewed external PR code with lab credentials.

- Identify the intended standing deployment by solution, environment, tenant and subscription. Check live resource IDs, identity and deployed revision. Use the existing authenticated session. Keep private state outside Git. Coordinate with active agents to serialize changes to the same target.
- Establish what should change. Compare against existing behavior, administrator settings, schedules, permissions, resource IDs, shared consumers and billable services. Inspect the proposed deployment for replacements and deletions. Use synthetic inputs and report-only modes. Use disposable resources for fresh install and teardown tests. Preserve standing deployments.
- Exercise the changed feature on the candidate, verify the output and repeat the deployment where relevant. Use scripts/Test-Deployment.ps1 if available. Confirm no duplicate side effects or unintended changes. Recheck affected behavior if the PR changes.
- Stop for target mismatch, new authority, unapproved delivery or destructive impact outside scope. On unexpected changes, investigate, restore only known test changes when safe, fix and rerun. Preserve recovery IDs and ownership state across interruptions.
- Summarize surprises, corrections and remaining risks briefly. Leave untested behavior pending when live validation is needed. Merge only within the request and after applicable checks pass. No automatic updates to customer environments.
