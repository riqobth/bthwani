# Reference and consistency analysis

Owner: [#89](https://github.com/riqobth/bthwani/issues/89).

## Reference baseline

As recorded in [#89](https://github.com/riqobth/bthwani/issues/89), the inspected
external reference is Fleetbase `dev-engine` addon (`461abda`) and Core API
(`e20c107`), informing scoped credential lifecycle, webhook registration and
delivery attempt logs. BTHWANI retains its own SQL authority, dedicated
separated grants, `useOperatorScopedAccess` UI isolation and Arabic-first
Operator surface. No reference code is imported.

## Structural safeguards

- No global Operator permission grants access to developer credentials or
  webhook management; independent grants are enforced in SQL.
- Outbound delivery never executes inside a domain write transaction.
- Secrets are hashed at rest and never returned after creation/rotation.
- WebSockets and public metrics endpoints are explicitly deferred until a
  demonstrated consumer exists.

## Current status

Specification, plan and task decomposition created. Implementation tasks T002–T007
remain pending. No production credentials or external consumers are configured.

## Current verification

The SQL runtime role is qualified for scoped credential reads and writes by
`backend/database/tests/shopping_runtime.sql`. Scope grants must be explicitly
provisioned by the protected owner. JSON contract tests cover redacted list
projections. The outbound transport rejects unsafe resolved addresses and
bounds responses. Webhook registration remains unavailable pending recoverable
protected signing keys and durable delivery processing. Credential authentication,
rotation, and independent consumer acceptance remain open.
