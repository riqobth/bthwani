# Plan 223 — Parcel Payload Attributes

1. **Database (`00200_parcel_payload_attributes.sql`)**:
   - Add `item_type`, `size_class`, `weight_grams`, and `fragile` columns with CHECK constraints on `logistics.parcel_requests`.
   - Update `logistics.parcel_json(p)` to include `itemType`, `sizeClass`, `weightGrams`, `fragile`.
   - Add 12-argument `logistics.create_parcel_request(...)` validating bounds and including payload columns in the `IS DISTINCT FROM` idempotent intent conflict check. Keep 8-argument overload delegating to the 12-argument function.
   - Update `logistics.captain_list_parcels(subject)` to project the 4 dispatch-fit fields on unassigned offers while keeping private customer fields excluded.
2. **Contract & Codegen**:
   - Add `ParcelItemType`, `ParcelSizeClass`, and optional payload properties on `CreateParcelRequestInput`, `ParcelRequest`, `CaptainParcelOffer`, and `CaptainParcelCustody`.
   - Update `backend/internal/modules/logistics/internal/queries/query.sql` to call the 12-argument function.
   - Regenerate `sqlc`, `oapi-codegen`, and `openapi-typescript`.
3. **Go & API Client**:
   - Validate and pass optional payload fields in `CreateParcelRequest` handler + unit tests.
   - Export `ParcelItemType`, `ParcelSizeClass`, and helper formatting in `@bthwani/api-client`.
4. **Applications**:
   - Update Customer `ParcelsPanel.tsx`, Captain `CaptainParcelsPanel.tsx`, and Operator `LogisticsPanel.tsx`.
5. **Verification**:
   - Real PostgreSQL fixture `parcel_payload_attributes.sql` via `tools/locked-migrate/verify.py`.
   - Go unit tests, OpenAPI validation, `pnpm run test:client`, `pnpm run check:live`, web builds.
   - Real Chrome verification via `verify_dev.py --mobility-logistics-only`.
