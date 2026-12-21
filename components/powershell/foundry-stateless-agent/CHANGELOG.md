# Changelog

## 0.1.8

- Require HTTP 200 for stateless Responses on both routes. Reject other statuses before interpreting a response body and preserve the observed status without retrying.
- Refresh the setup receipt through exact-version readback after synchronizing the new immutable revision.

## 0.1.7

- Add an explicit named-agent route option for a missing response `store` field while preserving the outgoing `store=false` request. Record the requested value and observed echo separately.
- Enumerate actual JSON fields during response validation and saved-definition verification, including when a field is named `Keys`.
- Refresh the setup receipt through exact-version readback after synchronizing the new immutable revision.

## 0.1.6

- Add a fixed reason code to sanitized response-validation failures without changing the response acceptance rules.
- Refresh the setup receipt through exact-version readback after synchronizing the new immutable revision.

## 0.1.5

- Add a sanitized token-limit detail to a rejected incomplete response when the service reports the exact documented reason.
- Refresh the setup receipt through exact-version readback after synchronizing the new immutable revision.

## 0.1.4

- Add an explicit agent-scoped Responses option that sends the verified agent version in the Azure version override header.
- Preserve the sanitized runtime failure stage and any received HTTP status for a single attempt.
- Refresh the setup receipt through exact-version readback after synchronizing the new immutable revision.

## 0.1.3

- Create the Foundry project after the model deployment to avoid concurrent writes on the same account.
- Sync the new immutable revision and refresh the setup receipt using exact-version readback.

## 0.1.2

- Compare all setup receipt bindings as ordinal strings and reject other JSON types before transport.
- Preserve date-shaped strings in Foundry HTTP payloads and validated structured output.
- Sync the new immutable revision and refresh the setup receipt using exact-version readback.

## 0.1.1

- Enforce Azure's two-character project-name minimum and assert the compiled constraint.
- Preserve the immutable 0.1.0 draft pin; existing pilot consumers upgrade through the standard sync tool and refresh their setup verification receipt.

## 0.1.0

- Source-only pilot for optional Foundry resources, prompt-agent version creation/readback and exact-version one-shot structured responses.
- Explicit store=false, no conversation linkage, tools, background jobs or automatic retries; bounded input, schema, network response and output.
- Consumer-owned authentication, data minimization, policy, lifecycle, permissions and output storage; no runtime access to Microsoft 365 or solution storage is granted to the agent.
- Initial Exchange adoption and a second generic report-advisory adoption shape are documented. No hosted acceptance or signed component release is claimed.
