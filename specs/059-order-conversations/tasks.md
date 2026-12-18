# Verification tasks

- [ ] Qualify migration, access, revocation, idempotency and concurrent sends.
- [ ] Generate and validate OpenAPI and SQL consumers.
- [ ] Exercise authenticated Customer and Merchant messages and recovery.

The locked migration verifier passed 172 checks, including the additive
upgrade and runtime privileges. The focused authenticated Chrome and API
journey passed 34 checks, including concurrent replay, revocation during send,
pagination and a lost response. Both Web exports and live checks passed.
