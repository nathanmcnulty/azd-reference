# Changelog

## 0.2.0 - 2026-12-26

- Select the managed Linux Node.js 26 LTS stack (`NODE|26`). Pass the App Service port to the existing foreground PM2 static server and retain SPA fallback.
- Keep the public parameters, outputs and managed file path unchanged. The plan still accepts a caller-selected SKU such as `B1` and defaults to `F1`.
- See the [report host contract](../../../docs/component-candidates.md#maester-hosting-templates) for runtime dependencies and consumer pins.

## 0.1.1 - 2026-09-19

- Preserve the existing web app delete-lock and Website Contributor assignment names during extraction.

## 0.1.0 - 2026-09-19

- Initial pilot release extracted from the optional Maester report web app deployment.
