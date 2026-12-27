# Reference and consistency analysis

Owner: [#89](https://github.com/riqobth/bthwani/issues/89).

## Reference decision

BTHWANI owns credential administration in
`backend/internal/modules/developer/`, the PostgreSQL `developer` schema
and `apps/operator/src/features/developer/`. Separate capability and owner
scope grants control access. No external code is imported.

The earlier Fleetbase dev-engine `461abda` and Core API `e20c107` comparison
informed the initial design. The current Core API
`6c16207c4578a42ba16a2a7ed39754919be90bbb` was also inspected at
`src/Http/Controllers/Internal/v1/ApiCredentialController.php`,
`WebhookEndpointController.php`, `WebhookRequestLogController.php` and
`migrations/2023_04_25_094311_create_api_credentials_table.php`.
IAM Engine revision `adc550f8ef6053c32f9fc6096641b28f73d6a6b9` was
available for comparison. Core API is AGPL-3.0. Its company-scoped credential
and webhook lifecycle informs the comparison. BTHWANI retains its independent
SQL authority, scoped grants and Arabic Operator interface.

## Verification and remaining scope

The Operator Web journey at `tests/journeys/developer-admin/verify.py`
uses an isolated database, identity service and API. It confirms that a
committed creation with a lost response is read back, remains blocked across
reload until reviewed, and can be revoked without creating a second key. A lost revocation response
is also reconciled through the persisted revoked state.
The browser stores only an account-scoped pending marker in session storage.
The secret is displayed once and is never stored in the browser checkpoint.

Credential primitives and signed loopback delivery have focused Go tests.
Webhook registration remains unavailable until a protected recoverable
signing-key provider and durable delivery owner are authorized and configured.
A real consumer, credential authentication and rotation, durable delivery
retries and recovery remain open. WebSocket fanout and public metrics are
deferred until a demonstrated consumer exists. No production integration is
activated.
