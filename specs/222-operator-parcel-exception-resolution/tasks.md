# Tasks 222: Operator Parcel Exception Visibility and Resolution

- [x] Inspect `00196`, `00198`, `parcel_exception.go`, and `LogisticsPanel.tsx`
- [x] Add migration `00199_operator_parcel_exception_resolution.sql`
- [x] Add SQL test `operator_parcel_exception_resolution.sql` and wire into `tools/locked-migrate/verify.py`
- [x] Update `backend/contracts/http/openapi.json` and `query.sql`, validate OpenAPI, and regenerate Go/TS code
- [x] Implement `ResolveOperatorParcelException` in Go with unit tests
- [x] Add `resolveOperatorParcelException` in `@bthwani/api-client`
- [x] Update `apps/operator/src/features/logistics/LogisticsPanel.tsx` with exception details and resolution modal
- [x] Extend `tests/journeys/mobility/parcel-browser.cjs`
- [x] Rebuild `backend/bthwani-api` and `apps/operator/dist`, run full verification suite
- [x] Commit local checkpoint and document evidence on issue `#57`
