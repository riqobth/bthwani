# Spec 148: Captain Vehicle Qualification Documents

**Issue:** #55 (Complete Store fulfilment, dispatch and fleet operations)  
**Status:** Implementing

## Problem
`fulfillment.captain_vehicles` (migration `00110`) stores basic vehicle metadata (`vehicle_type`, `plate_number`, `make_model`, `color`) and a single verification state, but does not track qualification documents (driver license, vehicle registration, insurance) or their expiration dates. Captains cannot record document numbers/expiry dates and Operators cannot review individual qualification documents during fleet onboarding or renewal.

## Scope
1. Add private table `fulfillment.captain_vehicle_documents` keyed by `(captain_person_id, doc_type)` with `doc_type IN ('driver_license', 'vehicle_registration', 'insurance')`, `document_number`, nullable `expires_on` date, `verification_state IN ('pending', 'verified', 'rejected')`, `review_note`, optimistic `revision`, and `updated_at`.
2. Enforce role-isolated `SECURITY DEFINER` SQL functions (`SET search_path = pg_catalog`, granted only to `scope_runtime`):
   - `fulfillment.list_captain_vehicle_documents(subject uuid)`
   - `fulfillment.upsert_captain_vehicle_document(subject uuid, d_type text, d_number text, d_expires date, expected_revision bigint)`
   - `fulfillment.operator_list_vehicle_documents()`
   - `fulfillment.operator_review_vehicle_document(target_captain bigint, d_type text, expected_revision bigint, next_state text, note text)`
3. Editing a document resets `verification_state` to `'pending'` and clears `review_note`, matching `captain_vehicles` behavior. Rejecting requires a non-empty `review_note`. Stale `revision` raises `40001` (`409 Conflict`).
4. Expose 4 HTTP endpoints in OpenAPI (`GET/PUT /captain/vehicle/documents`, `GET /operator/vehicles/documents`, `POST /operator/vehicles/{personId}/documents/review`).
5. Add Captain `VehicleDocumentsPanel` inside `VehiclePanel` and Operator `VehicleDocumentsPanel` inside `FleetPanel` (with expired/expiring badges and review actions).

## Out of Scope
- Binary file/image upload storage for document scans (kept metadata-only in this increment; no unapproved storage bucket added).
- Automatic dispatch blocking on expiry (surface clearly to Operator and Captain first; enforce policy only after Operator decision).

## Acceptance Criteria
- Migration `00120_captain_vehicle_documents.sql` passes `tools/locked-migrate/verify.py` including `v120` privilege checks (table revoked from `scope_runtime`).
- Real PostgreSQL integration test verifies non-captain `404`/`NULL`, vehicle-required validation, upsert, optimistic lock `409`, state reset on edit, reject-requires-note, and operator verify/reject lifecycle.
- Go unit tests, API client tests, Biome lint, workspace guard, and Nx affected typecheck all pass via `pnpm run check:fast`.
