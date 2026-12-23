# Plan 222: Operator Parcel Exception Visibility and Resolution

## Architecture & Separation
- Keep quoting (`logistics.operator_update_parcel`) separate from exception resolution (`logistics.operator_resolve_parcel_exception`) so quoting eligibility checks and custody-free constraints stay untouched.
- Reuse existing `logistics.parcel_json` output and `parcel_exception_recorded` constraint from `00198`.
- Existing `requireOperator`, `decodeParcelBody`, `parcelPgCode`, and `validExceptionNote` helpers in `backend/internal/modules/logistics` are reused directly.

## Changes
1. **Database**:
   - `backend/database/migrations/00199_operator_parcel_exception_resolution.sql`
   - `backend/database/tests/operator_parcel_exception_resolution.sql`
   - Register test in `tools/locked-migrate/verify.py`.
2. **Contract & Codegen**:
   - `backend/contracts/http/openapi.json`: add `ResolveOperatorParcelExceptionInput` and `POST /operator/parcels/{id}/exception/resolve`.
   - `backend/internal/modules/logistics/internal/queries/query.sql`: add `OperatorResolveParcelException`.
   - Regenerate `query.sql.go`, `api.gen.go`, and `api.generated.ts`.
3. **Backend**:
   - `backend/internal/modules/logistics/parcel_exception.go`: add `ResolveOperatorParcelException`.
   - `backend/internal/modules/logistics/parcel_exception_test.go`: add handler tests.
4. **Client & UI**:
   - `packages/api-client/src/operations/logistics.ts`: export/add `resolveOperatorParcelException`.
   - `apps/operator/src/features/logistics/LogisticsPanel.tsx`: show exception details and add resolution modal.
5. **Verification**:
   - Extend `tests/journeys/mobility/parcel-browser.cjs`.
   - Rebuild `backend/bthwani-api` and `apps/operator/dist`.
   - Run `verify.py`, Go tests, `test:client`, `check:live`, and Chrome `--mobility-logistics-only`.
