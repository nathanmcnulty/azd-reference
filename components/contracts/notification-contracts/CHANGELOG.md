# Notification contracts changelog

## 1.0.1

- Prepare a separate version for signing while preserving the published
  unsigned 1.0.0 tag. Both JSON schemas and their installation paths are
  unchanged. The component retains pilot status.

## 1.0.0

- Define the normalized notification envelope and safe delivery-result schemas.
- Preserve distinct Teams Workflow, Logic Apps connector, Bot Service, email, and custom transport identifiers.
- Require correlation and idempotency identifiers while excluding secrets, recipients, and rendered content from delivery evidence.
