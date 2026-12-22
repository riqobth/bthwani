# Spec 224 — Independent Parcel Access Details & Map Pin Coordinates

## Context & Reference Decision
Owning issue: **#57** (`Deliver independent courier and logistics service journeys`).
Reference comparison: Fleetbase Fleet-Ops `Place` carries optional exact coordinates alongside street address and building/access instructions (building, floor, gate, landmark). BTHWANI adapts this to its PostgreSQL-owned `logistics.parcel_requests` table using nullable paired `double precision` coordinates (`pickup_latitude`/`pickup_longitude`, `dropoff_latitude`/`dropoff_longitude`) and optional trimmed access notes (`pickup_access_note`, `dropoff_access_note`), without requiring PostGIS, device location permission, or a new map SDK dependency.

## Requirements
1. Optional independent pickup and drop-off access notes and pin coordinates on parcel creation and readback:
   - `pickupAccessNote`: trimmed string `1..160` chars, no control chars (nullable)
   - `dropoffAccessNote`: trimmed string `1..160` chars, no control chars (nullable)
   - `pickupLatitude` / `pickupLongitude`: both null or both finite numbers in `[-90, 90]` / `[-180, 180]`
   - `dropoffLatitude` / `dropoffLongitude`: both null or both finite numbers in `[-90, 90]` / `[-180, 180]`
   - Reject half-pairs (latitude without longitude or vice versa) at DB, Go, and client layers.
2. Idempotent request intent check:
   - Replaying the same `requestId` with different access notes or coordinates MUST fail with `23505` / HTTP `409`.
3. Strict custody & offer privacy boundary:
   - Unassigned Captain offers (`captain_list_parcels` when unassigned) MUST NOT expose `pickupAccessNote`, `dropoffAccessNote`, `pickupLatitude`, `pickupLongitude`, `dropoffLatitude`, or `dropoffLongitude`.
   - Assigned Captain, owning Customer, and active Operator receive all 6 fields via `logistics.parcel_json(p)`.
4. Backward compatibility:
   - Existing 8-argument and 12-argument `logistics.create_parcel_request(...)` SQL callers and OpenAPI clients omitting these fields continue to work seamlessly.
5. UI across all three roles:
   - Customer (`ParcelsPanel.tsx`): optional Arabic inputs for pickup/drop-off access notes and manual latitude/longitude coordinates (works when device location permission is denied); displays saved access details and pins on parcel cards.
   - Captain (`CaptainParcelsPanel.tsx` & `transport-directions.ts`): displays access notes and pins **only** on assigned parcels; `DirectionsButton` prefers exact `lat,lng` coordinates when present.
   - Operator (`LogisticsPanel.tsx`): displays access notes and coordinates on parcel rows to support quoting and exception review.

## Location selection

On native clients, offer map selection using the existing Expo Maps integration.
Android uses Google Maps and iOS uses the configured Apple Maps integration.
Selecting a point requires confirmation and does not request device location.
Manual coordinates remain available as an optional fallback and on Web.
Changing an address or service area clears that endpoint's coordinates and
access instructions. The other endpoint remains unchanged. A pending request
cannot be edited while its outcome is unresolved.
