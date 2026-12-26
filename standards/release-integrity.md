# Release integrity

## Source templates

Publish a versioned snapshot of the tested default branch. Keep version tags
immutable. Source templates do not require local signing or another reviewer.
For repositories using the tag-triggered source workflow, create an annotated
tag on the tested commit. The workflow checks the tag object, commit and branch
ancestry and attests the generated archive.

New solutions and Risk-Based CA use [Publish solution](../tooling/solution/release.yml).
Bump `metadata.template` in `azure.yaml`, merge after tests, and dispatch
from protected main with notes and the change impact. The workflow publishes
a release with GitHub source archives and a GUI update declaration. It does
not run azd or contact customer environments.

## Components and built artifacts

Keep the existing signed component tags for consumers of the legacy update
feed. The [component release procedure](../docs/component-releases.md) and
`portfolio/release-integrity.json` apply to that feed and the registered
artifact workflows. The signed starter under `skeleton` is available for
maintainers who need that format. The new solution command selects the
simpler source workflow by default.

## Artifact requirements

- Every version tag produces a deterministic source-release archive from the
  exact tagged commit. This gives source-only templates a verifiable artifact,
  even when they do not compile a binary.
- Every binary, container, package, or other published build artifact receives
  its own provenance attestation. Do not attest a checksum or an unrelated
  directory in place of the artifact.
- Generate the attestation with the pinned `actions/attest` action and only the
  permissions it needs: `contents: read`, `id-token: write`, and
  `attestations: write`. Add `packages: write` only when publishing a
  container, and add linked-artifact metadata permissions only when that
  feature is deliberately used.
- Generate an SBOM when the repository produces a built artifact; an SBOM
  attestation is recommended alongside the artifact provenance.
- Keep the release workflow read-only with respect to repository contents. It
  must not mint a long-lived credential or embed a signing key.

The starter workflow uses GitHub's SLSA provenance predicate and full commit
SHAs for every action. Consumers can verify a downloaded bundle with
`gh attestation verify <path> -R OWNER/REPOSITORY`.

## Registered workflow for Azure Deployment Studio

The Reference checker uses the starter workflow unless the caller selects the
exact `nathanmcnulty/azd-gui` repository. Run the static audit against a clean
checkout of that repository.

```powershell
$guiRoot = (Resolve-Path -LiteralPath ../azd-gui).Path
./tooling/Test-AzdReleaseIntegrity.ps1 -RepositoryRoot $guiRoot -AuditRepository nathanmcnulty/azd-gui -FailOnFindings
```

The bundled policy version 1.1 records the reviewed GUI commit and SHA-256
hashes of the existing GUI workflow and guards from its
[signed release review](https://github.com/nathanmcnulty/azd-gui/pull/224).
Use the bundled policy for this audit so a caller-supplied policy cannot replace
those pins. Review changes to the workflow or guards before updating the
registration. The checker reads the supplied checkout offline. Checking protected tag settings,
a signed tag, or an actual release's attestations requires separate evidence.

The reviewed workflow gives `contents: write` only to its existing draft
staging job. That job depends on successful attestation, runs on the exact
repository's version tags, rechecks the tag and artifact, and refuses to update
a public release. The workflow pin covers those restrictions. The build and
attestation jobs keep `contents: read`.
