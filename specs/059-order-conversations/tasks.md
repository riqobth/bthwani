# Verification tasks

- [x] Qualify migration, access, revocation, idempotency and concurrent sends.
- [x] Generate and validate OpenAPI and SQL consumers.
- [x] Exercise authenticated Customer and Merchant messages and recovery.

The locked migration verifier passed 172 checks, including the additive
upgrade and runtime privileges. The focused authenticated Chrome and API
journey passed 34 checks, including concurrent replay, revocation during send,
pagination and a lost response. Both Web exports and live checks passed.

Current contract validation passed. Isolated sqlc generation matched 45 Go files, and generated OpenAPI Go and TypeScript bindings matched the repository.

Checked tasks refer to the historical verification recorded above. Recheck affected behavior when source or acceptance changes.
