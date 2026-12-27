# Tasks — Operator developer administration

Owner: [#89](https://github.com/riqobth/bthwani/issues/89).

- [x] T001 Inspect owning issue #89, current backend modules and Operator scoped-access foundation.
- [x] T002 Add forward migration for `developer` schema (`00290_developer_administration.sql`) with separated grants and hash-only secret storage; verified on isolated PostgreSQL `0→291`.
- [x] T003 Implement `backend/internal/modules/developer/` (completed across `5b04ee24`, `668645e0`, `e1650cfb`, `d184c6fa`; `developer.go`, `delivery.go`, `http.go`, `module.go`, `store.go` and tests pass).
- [x] T004 Expose `/operator/developer/*` in OpenAPI, regenerate Go/TS bindings and wire composition (`7a9e6626`).
- [x] T005 Build `apps/operator/src/features/developer/` using `useOperatorScopedAccess` and `OperatorWriteScope` (`7a9e6626`, `DeveloperAdminPanel.tsx`).
- [x] T006 Qualify Go unit tests (`go test ./...`), client tests and typecheck; PostgreSQL migration suite tracked via `tools/locked-migrate/verify.py`.
- [x] T007 Record reference comparison, evidence and remaining scope in #89.
- [x] Qualify Operator recovery after a committed creation loses its response, including reload and a lost revocation response.
- [ ] Qualify an actual credential consumer, rotation and durable signed webhook delivery after protected dependencies are admitted.
