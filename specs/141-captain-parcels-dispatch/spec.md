# Spec 141 — Captain Parcels Dispatch & Lifecycle

**Owner:** Issue #57 (Independent courier and logistics service journeys)
**Branch:** `codex/post87-receipt-integrity`

## Problem
The independent `logistics` parcel module supports Customer creation/cancellation (`ParcelsPanel.tsx`) and Operator monitoring/quoting (`LogisticsPanel.tsx`), but lacks Captain endpoints and a Captain UI. Captains cannot view available parcel requests or accept, pick up, and deliver them.

## Scope & Architecture
Mirror the proven `mobility` Captain rides pattern (`00112_mobility_rides.sql`, `backend/internal/modules/mobility/rides.go`, `apps/captain/src/features/mobility/CaptainRidesPanel.tsx`).

### Database (`00115_captain_parcels.sql`)
- Add nullable `captain_person_id bigint REFERENCES identity.people(id)` on `logistics.parcel_requests`.
- Add partial index `parcel_requests_captain_idx` on `(captain_person_id, id DESC) WHERE captain_person_id IS NOT NULL`.
- Update `logistics.parcel_json(p)` to include `'captainPersonId', p.captain_person_id`.
- Add `logistics.captain_list_parcels(subject uuid) RETURNS jsonb`:
  - Resolves active Captain via `identity.identity_links` + `fulfillment.captains` (`c.active = true`).
  - Returns `NULL` (HTTP 403) for non-Captains or inactive Captains.
  - Returns unassigned `requested`/`quoted` parcels plus parcels assigned to this Captain.
- Add `logistics.captain_transition_parcel(subject uuid, target_id bigint, expected_revision bigint, action text) RETURNS jsonb`:
  - Resolves active Captain; raises `42501` (HTTP 403) if not active Captain.
  - Locks target parcel row `FOR UPDATE` (race-safe single assignment).
  - Returns `NULL` (HTTP 404) if parcel does not exist.
  - Raises `40001` (HTTP 409) if `revision <> expected_revision`.
  - Allowed state transitions:
    - `accept`: `requested` or `quoted` (and `captain_person_id IS NULL`) -> `accepted`, sets `captain_person_id = cap_id`.
    - `pickup`: `accepted` (and `captain_person_id = cap_id`) -> `in_transit`.
    - `deliver`: `in_transit` (and `captain_person_id = cap_id`) -> `delivered`.
    - Anything else raises `22023` (HTTP 400).
  - Increments `revision` and updates `updated_at = clock_timestamp()`.
- Forward-only `-- +goose Down` comment preserving parcel history.

### HTTP Contract (`openapi.json`)
- `ParcelRequest`: add optional nullable `captainPersonId`.
- `TransitionCaptainParcelInput`: `{ revision: integer >= 1, action: "accept" | "pickup" | "deliver" }`.
- `GET /captain/parcels` (`ListCaptainParcels`): 200 `ParcelRequest[]`, 401, 403, 503.
- `POST /captain/parcels/{id}/transition` (`TransitionCaptainParcel`): 200 `ParcelRequest`, 400, 401, 403, 404, 409, 503.

### Clients & UI
- `@bthwani/api-client`: `captainParcels`, `transitionCaptainParcel`, strict `captainPersonId` parsing, receipt ID check (`receipt.id !== id` -> 503).
- `apps/captain`: `CaptainParcelsPanel.tsx` wired into `CaptainNavigation` (`parcels` page, `package` icon) and `CaptainScreen`.

## Acceptance Criteria
1. `tools/locked-migrate/verify.py` passes cleanly with `00115_captain_parcels.sql`.
2. `go test -race ./internal/modules/logistics/... ./internal/transport/httpapi/...` passes (including 401/403/400/404/409 and persistence-outcome checks).
3. `packages/api-client` tests cover `captainParcels`, `transitionCaptainParcel`, invalid inputs, and receipt ID mismatch.
4. Live end-to-end flow: Customer creates parcel -> Captain sees it on `?page=parcels`, accepts -> picks up -> delivers -> Customer sees `delivered`.
5. `pnpm run check:fast` passes with zero Biome lint or typecheck errors.
