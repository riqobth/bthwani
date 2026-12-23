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

Text drafts survive order-filter remounts in session-scoped memory, keyed by
client, Store and order. A different order never receives the draft. Sending
successfully or losing authorization clears the corresponding text. Drafts
are not written to device storage.

Live/fast checks and all Web builds passed. The focused order-history Chrome
and API qualification passed 43 checks, including switching to a historical
conversation and reopening the original draft, lost-send recovery, and
authorization checks. Cleanup was verified. The first browser assertion
expected a reopened conversation without pressing its open button. The
corrected interaction passed. Native behavior remains unverified.

A denied read acknowledgment now clears private conversation drafts and
hides the previously loaded messages until an authorized read succeeds.
An earlier in-flight read cannot restore the cleared view. The focused
Chrome/API qualification passed 43 checks, including denial and recovery,
after correcting the test route used during reload. Live/fast checks and
Customer/Merchant Web exports passed. Native behavior remains unverified.
