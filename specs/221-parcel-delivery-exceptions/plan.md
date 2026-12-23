# Plan

Adapt Fleetbase's failed-delivery exception and return-to-sender lifecycle to the BTHWANI `logistics` owner (`#57`).

1. Add forward migration `00198_parcel_delivery_exceptions.sql` extending status/columns, adding `logistics.captain_report_parcel_exception`, updating `logistics.captain_transition_parcel` with `retry_delivery` and `mark_returned`, updating `logistics.parcel_json` and `logistics.customer_parcel_history`.
2. Add PostgreSQL test `backend/database/tests/parcel_delivery_exceptions.sql` and wire into `tools/locked-migrate/verify.py`.
3. Update `backend/contracts/http/openapi.json`, regenerate Go server (`oapi-codegen`), `sqlc` queries, and TS client types (`openapi-typescript`).
4. Add `ReportCaptainParcelException` handler in `backend/internal/modules/logistics/` with unit tests.
5. Update `packages/api-client/src/operations/logistics.ts`, Captain, Customer, and Operator panels with Arabic labels, exception reporting modal/inline form, retry and return actions, and conflict recovery.
6. Verify with `tools/locked-migrate/verify.py`, Go tests, `pnpm run test:client`, `pnpm run check:live`, Operator web build, and focused Chrome journey (`--mobility-logistics-only`).
