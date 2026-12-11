# Changelog

## 0.1.0

- Package the reviewed Container App Job prototype's projection, reader, private infrastructure, staged authentication, and image build inputs as a source-only pilot.
- Record the exact prototype commit and SHA-256 of each copied file in `prototype-sources.json`.
- Keep the original build-context layout inside one vendored directory. The host owns the runner, setup, feature flags, and cleanup.
