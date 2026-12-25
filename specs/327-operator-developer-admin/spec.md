# Operator developer administration

Owner: [#89](https://github.com/riqobth/bthwani/issues/89).

## Proposed bounded outcome

An authorized Operator with explicit developer-administration grants can manage
scoped synthetic API credentials and outbound webhook endpoints for an approved
external consumer, inspect redacted delivery attempts, rotate or revoke keys,
and retry failed deliveries without duplicating domain events.

Operator is strictly the management surface. Domain owners retain event
authority, payload generation and all business writes. Ordinary Operator staff
without developer-administration grants see a scoped denial (`403`) isolated
via `useOperatorScopedAccess` without losing their session.

## Scope

### In scope (first increment)
- Scoped API credentials bound to explicit permission scopes and tenant/owner
  boundaries, stored as salted/hashed secrets with one-time plaintext display at
  creation and rotation.
- Rotation with bounded overlap or immediate revocation; revoked credentials
  fail closed on the next request.
- Outbound webhook endpoint registration with strict destination validation
  (HTTPS outside loopback synthetic test mode, private/link-local/metadata IP
  denial to prevent SSRF, redirect denial, bounded timeout and payload size).
- HMAC-SHA256 signed event delivery with stable event ID, timestamp header,
  idempotent retry schedule and bounded attempts.
- Redacted delivery-attempt log and diagnostic readback (never exposing raw
  secrets, Authorization headers, signing keys or full private payloads).
- Explicit SQL grants separated from ordinary Operator admission and policy
  grants.

### Out of scope (deferred until demonstrated consumer)
- WebSocket streaming fanout.
- Public metrics/telemetry scraping endpoints.
- Real external production consumers, third-party billing or commercial terms.

## Rules and invariants

- **Least privilege:** Separate grants for reading developer diagnostics,
  managing credentials, and managing webhook endpoints. Scoped `403` never
  invalidates an active Operator session.
- **Zero secret persistence in plaintext:** Only one-way hash + short non-secret
  prefix/key ID are persisted. Diagnostics and logs redact all credentials and
  signing secrets.
- **SSRF and destination safety:** Validate DNS/IP before connect, reject
  unspecified/private/link-local/loopback/metadata targets in non-test modes,
  forbid redirects and cap response size.
- **Domain event authority:** Event identity (`event_id`) is immutable across
  retries and duplicates. No webhook delivery or retry may trigger a duplicate
  domain write.
- **Unknown outcomes:** Persist delivery attempt intent before outbound HTTP
  call; classify timeouts and transport errors as unknown/retryable without
  claiming success or failure falsely.
- **Cross-tenant isolation:** Every credential and webhook subscription is
  strictly scoped; foreign or revoked access returns concealed denial.

## Acceptance

- Unit, SQL and HTTP contract tests covering credential creation, one-time
  secret disclosure, prefix lookup, rotation, revocation and cross-tenant denial.
- Negative SSRF tests covering private IP, metadata IP, redirect and oversized
  response denial.
- Signed webhook verification (HMAC-SHA256 timestamp + body), duplicate
  delivery preserving `event_id`, bounded retry and redacted diagnostic readback.
- Operator Web panel with `useOperatorScopedAccess` isolating independent `403`
  denials and Real Chrome qualification using a synthetic loopback consumer.
- Recovery from unknown delivery outcome after simulated timeout without
  repeating domain effects.
