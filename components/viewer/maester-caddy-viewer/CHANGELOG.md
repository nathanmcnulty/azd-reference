# Changelog

## 2.0.0

- Capture the Container Apps Job projection from azd-maester-containerappjob at 97143069f54518086e09179f616aaaae3bb2fa4c. Pointers and manifests require schema 2.0 and maester-viewer-content-v3.
- Existing Container Apps Job pilots already using this projection can synchronize the ledger and lock with only the local stream variable rename described below. Keep Automation on 1.0.0. For a schema migration, stage a separate report location, generate fresh reports with the matching writer and verify the reader before switching. Keep the old reader and location together for rollback.

## 1.0.0

- Capture the Azure Automation pilot from azd-maester-azureautomation at aaefce137eee8197b6701525d3e98da2e0b43214. Keep its schema 1.0 projection and require the Maester 3.0.0 package and compressed report template.
- Existing Automation pilots with these overrides can synchronize this revision with only a local stream variable renamed to avoid shadowing PowerShell’s automatic input variable. Older Maester 2.x deployments should stay pinned until their producer and worker can be migrated together. Build and verify a separate worker against new reports before switching readers. Retain the previous image and reports for rollback.

## 0.2.2

- Allow existing 0.2.1 pilot consumers to synchronize the reviewed worker recipe and content-policy ledger with their existing component lock intact. The worker recipe and supported Maester pairings retain the bytes verified in #204.

## 0.2.1

- Build the worker with the exact Maester 2.2.0 or 2.3.0 package and matching approved template. Keep 2.2.0 as the default and reject unsupported versions or mismatched hash overrides.

## 0.2.0

- Qualify the checksum-pinned Maester 2.3.0 report in a separate inert data envelope with digest-bound executable content.
- Preserve the Maester 2.2.0 content projection and its independently revalidated bytes.
- Record the derived content module and exact 2.3.0 inputs in the content-policy source ledger. The prototype ledger remains the historical record of the original twelve files.

## 0.1.0

- Package the reviewed Container App Job prototype's projection, reader, private infrastructure, staged authentication, and image build inputs as a source-only pilot.
- Record the exact prototype commit and SHA-256 of each copied file in `prototype-sources.json`.
- Keep the original build-context layout inside one vendored directory. The host owns the runner, setup, feature flags, and cleanup.
