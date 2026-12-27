# Contributing

Use the portfolio terms defined in [`docs/nomenclature.md`](docs/nomenclature.md)
when proposing a solution, component, wrapper, contract, or mode.

Use PowerShell 7.6 or later and Pester 6.2 or later for all authoring and
validation. Use Node.js 26 LTS for repository tests and catalog authoring.
See the [validation setup](README.md#requirements-and-validation).

## Promotion rule

A reusable component should normally have two real consumers or one proven
consumer plus a second reviewed adoption plan. Keep solution-specific code in its
own repository until that evidence exists.

When a solution moves from `azd-work-in-progress` to a standalone repository,
follow [`standards/standalone-promotion.md`](standards/standalone-promotion.md).
The promotion requires linked standalone, registry, and incubation-removal
changes; a public repository alone is not a complete portfolio registration.

## Component changes

Every component change must:

1. update its `component.json` semantic version;
2. preserve or explicitly version its public contract;
3. add or update focused tests;
4. document migration steps for a breaking change; and
5. prove synchronization and drift detection in a temporary consumer.

After review, create `component/<id>/v<version>` at the reviewed commit. Never
move or reuse a component release tag.

Do not edit generated copies in an example. Change the canonical component and
run the synchronization tooling.

## Issues and pull requests

Use the shared [`azd-maintain` skill](skills/azd-maintain/SKILL.md) for the
portfolio maintenance workflow.

Use GitHub Issues in the owning repository. Search for an existing issue before
opening one. Describe the outcome, any blocker, and relevant dependencies in a
few lines. Link the issue from the pull request.

Use a focused branch and run the fastest relevant repository checks. For a bug
fix, have the implementing agent reproduce the failure offline where practical
and verify the fix with a focused regression check. Summarize the change and
checks in the pull request. The maintainer can review and merge directly.
