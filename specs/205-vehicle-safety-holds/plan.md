# Plan — 205 Vehicle Safety Holds

## Scope

Checkpoint 1 (this slice): canonical SQL schema, `SECURITY DEFINER` functions, `fulfillment.transition` enforcement, and real PostgreSQL verification (including concurrent claim vs safety-hold race check).

Deferred follow-ups (separate slices, recorded on #55):
- OpenAPI / Go / TypeScript API client bindings and Operator/Captain UI controls for placing/releasing/viewing safety holds.
- Extending safety hold checks to `mobility` and `logistics` dispatch paths.
- Multi-vehicle support per Captain (currently `fulfillment.captain_vehicles` is PK `captain_person_id`).

## Design & Lock Order

1. Table `fulfillment.vehicle_safety_holds` with partial unique index `WHERE released_at IS NULL`.
2. Reuse `fulfillment.maintenance_operator(subject uuid)`? Better to reuse the existing canonical helper or define a tiny check against `operators.operators` directly (Wait: `maintenance_operator` is already `SECURITY DEFINER` and revoked from `scope_runtime`, so calling it inside our `SECURITY DEFINER` functions reuses the exact owner helper without duplicating!).
3. Lock order:
   - `place_vehicle_safety_hold` / `release_vehicle_safety_hold`: advisory lock on `request_id` -> `fulfillment.captain_vehicles FOR UPDATE`.
   - `fulfillment.transition`: `commerce.orders FOR UPDATE` -> `fulfillment.captains FOR SHARE` -> `fulfillment.captain_vehicles FOR SHARE`.
   - No cycle is possible because hold commands never lock `commerce.orders` or `fulfillment.captains`.
4. All previous behavior of `fulfillment.transition` from migration `00130_platform_captain_cash_coverage.sql` is preserved verbatim except the three targeted eligibility guards (`request`, `claim`, `authorize`).
