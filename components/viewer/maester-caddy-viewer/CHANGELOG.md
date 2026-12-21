# Changelog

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
