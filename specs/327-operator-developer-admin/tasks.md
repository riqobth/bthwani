# Tasks — Operator developer administration

Owner: [#89](https://github.com/riqobth/bthwani/issues/89).

- [x] T001 Inspect owning issue #89, current backend modules and Operator scoped-access foundation.
- [ ] T002 Add forward migration for `developer` schema with separated grants and hash-only secret storage.
- [ ] T003 Implement `backend/internal/modules/developer/` (credentials, scopes, SSRF destination validator, HMAC signer, delivery state machine, redaction).
- [ ] T004 Expose `/operator/developer/*` in OpenAPI, regenerate Go/TS bindings and wire composition.
- [ ] T005 Build `apps/operator/src/features/developer/` using `useOperatorScopedAccess` and `OperatorWriteScope`.
- [ ] T006 Qualify Go unit tests, PostgreSQL migration/grant tests, synthetic consumer and Real Chrome journey.
- [ ] T007 Record reference comparison, evidence and remaining scope in #89.
