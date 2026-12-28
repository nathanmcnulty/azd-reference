# Maester Caddy viewer pilot contract

[Reference #127](https://github.com/nathanmcnulty/azd-reference/issues/127)
covers a source-only pilot for the private report projection and Caddy viewer.
Container App Job and Azure Automation are the first intended consumers.
Function App remains in the scope of the
[Maester coordination issue](https://github.com/nathanmcnulty/azd-maester/issues/5).
The [SWA Standard viewer](https://github.com/nathanmcnulty/azd-reference/issues/128)
has a separate authorization and publication contract.

## Choosing a worker

For Container Apps Job with Maester 3.0.0, pin viewer 2.0.0. Both the
pointer and manifest require schema 2.0 and `maester-viewer-content-v3`.
Use a separate report location for a schema change. Verify a newly generated
report before switching the reader. Keep schema 1.0 reports with their reader.

For Azure Automation with Maester 3.0.0, pin viewer 1.0.0. It retains schema
1.0 pointers and manifests. The worker accepts only the pinned 3.0.0 package
and compressed template. Build both targets from the same synchronized context
with the default version. Verify new reports in isolation before changing any
reader. Keep the previous image and reports together for rollback.

## Original source and Maester 2.x builds

The following instructions apply to the historical 0.2.2 source at
[Reference b7c8e44](https://github.com/nathanmcnulty/azd-reference/tree/b7c8e448022b86f6dc85376e4e2b03a57f3dfcb2/components/viewer/maester-caddy-viewer).

The starting point is the
[reviewed Container prototype at 7abdfa96d340aa9f31da82e22f6b3d12415cee82](https://github.com/nathanmcnulty/azd-maester-containerappjob/tree/7abdfa96d340aa9f31da82e22f6b3d12415cee82)
and the
[merged design at 870cbe89dc00928935e145eb33e9799361221de0](https://github.com/nathanmcnulty/azd-maester/blob/870cbe89dc00928935e145eb33e9799361221de0/docs/report-viewer-design.md).
The original source-only pilot is
[`maester-caddy-viewer@0.1.0`](https://github.com/nathanmcnulty/azd-reference/blob/a4ca068c7c61b9776acb792cc7aaedc969d76f11/components/viewer/maester-caddy-viewer/component.json).
The [prototype source ledger](../components/viewer/maester-caddy-viewer/prototype-sources.json)
records the exact upstream commit and SHA-256 of each of the 12 reviewed files.

| Reference-managed boundary | Paths inside the vendor directory |
| --- | --- |
| Projection protocol and content qualification | `scripts/Maester.ViewerProjection.psm1`, `scripts/Maester.ViewerContent.psm1` |
| Projection reader and worker | `scripts/Maester.ViewerIdentity.psm1`, `scripts/Maester.ViewerWorker.psm1`, `scripts/Start-MaesterViewer.ps1` |
| Private viewer and staged auth | `infra/modules/maester-viewer-private.bicep`, `infra/modules/maester-viewer-auth.bicep` |
| Image build and fixed proxy policy | `viewer/Dockerfile`, `viewer/Caddyfile`, `viewer/debian-inrelease.sha256`, `viewer/debian-snapshot.sources`, `viewer/syft.yaml` |

The target root is `viewer/vendor/Azd.MaesterCaddyViewer/`. Use that directory
as the Docker build context and its `viewer/Dockerfile` as the build file.
The original relative COPY paths then resolve to the managed scripts and
configuration. The worker's Maester report template is extracted from the
hash-pinned Maester package during the build. The template, Caddy binary,
PowerShell runtime, and base images are build inputs rather than source files
vendored into each consumer.

Pilot 0.1.0 accepts the exact Maester 2.2.0 report template. The current
reviewed default [Container Apps Job runtime package lock](https://github.com/nathanmcnulty/azd-maester-containerappjob/blob/3879b2b842d219fe01459eb074fdcba3749a1248/runtime-packages.lock.json)
pins Maester 2.3.0. A synthetic offline replay with genuine pinned packages
accepted and revalidated the 2.2.0 template. The production template hash
check rejected 2.3.0, and a separate diagnostic rejected its changed Markdown
URL transformation boundary.

The [0.2.0 source pilot](../components/viewer/maester-caddy-viewer/component.json)
adds a separate projection for the exact 2.3.0 template and preserves the
original 2.2.0 projection. The [content-policy source ledger](https://github.com/nathanmcnulty/azd-reference/blob/b7c8e448022b86f6dc85376e4e2b03a57f3dfcb2/components/viewer/maester-caddy-viewer/content-policy-sources.json)
identifies the derived module and its pinned package, template, and executable
script inputs. The original prototype ledger remains the record of the
reviewed 0.1.0 files.

The 0.2.2 source pilot carries the worker recipe qualified in #204. Upgrade an
existing 0.2.1 pilot lock using `Sync-AzdComponent.ps1 -Revision` at the reviewed
0.2.2 source commit. Synchronization compares the managed file set and SHA-256
hashes before updating a lock. A source revision that changes managed content
requires a new component version.

The worker recipe selects 2.2.0 by default and bundles one template.
From the component source directory (or its exact synchronized vendor directory),
build a worker for a Maester 2.3.0 producer with:

```sh
docker buildx build --platform linux/amd64 --target worker \
  --build-arg MAESTER_VERSION=2.3.0 -f viewer/Dockerfile .
```

The recipe checks the package SHA-256 before extraction and the template SHA-256
before copying it into the worker. The content-policy source ledger records both
2.3.0 hashes. If the caller passes explicit `MAESTER_SHA256` or
`MAESTER_TEMPLATE_SHA256` arguments, each must match the selected version. Build
the `caddy` target from the same recipe with the same selection. For 2.2.0,
omit the version argument or set it explicitly to `2.2.0`.

To qualify the built worker, verify its installed template digest and use the
matching package writer to generate a synthetic report. Compare publisher and
worker projection bytes, verify deterministic re-projection and reject modified
templates, mismatched versions and altered report envelopes. In a browser,
verify the expected report views render and that projected data creates no
active outbound links or image requests. Retained-snapshot continuity and
rollback need separate evidence whenever the installed template changes. Signed
image digest, SBOM, and native qualification remain separate gates.

The runner, setup hooks, deployment wiring, feature flags, and owned cleanup
stay host-owned. For source qualification, synchronize from an exact full
Reference commit with `Sync-AzdComponent.ps1 -Revision` into a disposable target.
Check the generated component lock with `Test-AzdComponentDrift.ps1`. A future
consumer needs LF attributes for the vendor directory before staging the copies,
so Git checkouts preserve their recorded SHA-256 on Windows as well. Runtime
execution uses those local copies. Portfolio consumption follows the separate
[component release contract](component-releases.md).

## Projection, identity and ingress

- Publish qualified, bounded report bytes into a dedicated private projection
  container separate from the archive. Immutable report and manifest objects
  bind tenant, environment, run, byte length and SHA-256. Publish the pointer
  last with an ETag condition and an ordered generation rule that prevents an
  older writer from replacing a newer projection.
- The worker reads the selected immutable objects within fixed resource limits
  and swaps a verified in-memory snapshot atomically. Invalid startup content
  stays unavailable. Refresh failure may retain a last-known-good snapshot
  only within its configured stale limit. Reports supply content only.
- The viewer uses a dedicated identity with Blob Data Reader at the projection
  container. Archive access, Graph access, storage keys and resource writes
  are outside that identity's authority. Caddy and the worker share the
  Container App trust boundary. Only Caddy receives ingress and forwards
  fixed GET/HEAD routes to the literal loopback worker endpoint.
- The fixed HTTPS auth policy binds the expected tenant, client audience and
  approved group. Auth configuration and verified readback precede ingress.
  Missing or invalid authorization fails closed. Report contents cannot set
  auth policy, change the proxy target or select a publication destination.
- Viewer options default off and are mutually exclusive. Conflicting options
  and invalid target or audience inputs fail before writes. The existing
  `-IncludeWebApp` App Service path retains its behavior. Cleanup is bounded
  to resources with verified ownership.

## Image evidence and approval gates

The [prototype PR](https://github.com/nathanmcnulty/azd-maester-containerappjob/pull/29)
records 205 passing tests at the pinned head, local Caddy/worker checks and
unsigned Syft/SPDX build evidence. The image contract requires an immutable
registry digest for each image, complete reviewed SBOM coverage including
copied runtime artifacts and application files, and verifiable signatures and
provenance bound to the same digest and exact reviewed source and build inputs.
The existing build records can inform that review.

Registry and signing identity selection and publication approval are owner
decisions. Tenant audience, role assignments and resource ownership are
separate decisions. Native qualification has its own approval and evidence
gates for the integrated candidate, including authorized and denied access,
exact report and asset delivery, hostname and worker-port boundaries, cold
start and scale, rotation, rollback and owned cleanup. Earlier disposable Blob
protocol and read-only identity trials establish those narrower boundaries.

## Two-host adoption and promotion

The existing App Service component `maester-report-webapp@0.1.1` is pinned in
both host locks to
[Reference 79f0608c672639aae0f0ed96d160b1eb17cfc08f](https://github.com/nathanmcnulty/azd-reference/blob/79f0608c672639aae0f0ed96d160b1eb17cfc08f/components/bicep/maester-report-webapp/maester-report-webapp.bicep).
The canonical file and both vendored copies share SHA-256
`4b12708c76489f3f20e031fdafc706a3062276ef4a83fda7f5109f4cbd902972`.
These copied bytes establish App Service provenance.
[Container lock](https://github.com/nathanmcnulty/azd-maester-containerappjob/blob/8a21f795074e05ee005dee06a76e9bc4cef6cfe2/azd-components.lock.json) ·
[Automation lock](https://github.com/nathanmcnulty/azd-maester-azureautomation/blob/dacb7dd48f75c570faa1e8d793683f5bd0d6e31e/azd-components.lock.json)

[Reference #129](https://github.com/nathanmcnulty/azd-reference/issues/129)
awaits the immutable Caddy pilot and exact adoption heads for
[Container App Job #42](https://github.com/nathanmcnulty/azd-maester-containerappjob/issues/42)
and [Azure Automation #36](https://github.com/nathanmcnulty/azd-maester-azureautomation/issues/36).
The promotion review compares the Caddy component, image and config pins,
managed file hashes and actual caller behavior in each host. It records
outstanding native gates and returns a promotion recommendation. Release,
catalog enforcement and further adoption require separate authorization.
