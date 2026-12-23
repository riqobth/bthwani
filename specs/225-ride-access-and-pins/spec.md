# Spec 225 — Independent Ride Access Details & Map Pin Coordinates

## Context & Reference Decision
Owning issue: **#56** (`Deliver independent passenger transport journeys`).
Parity with `specs/224-parcel-access-and-pins` (v201, #57). Adapts optional exact coordinates and pickup/drop-off access instructions to PostgreSQL-owned `mobility.rides` without requiring PostGIS, device GPS permission, or a new map SDK dependency.

## Requirements
1. Optional independent pickup and drop-off access notes and pin coordinates on ride request and readback:
   - `pickupAccessNote` / `dropoffAccessNote`: trimmed string `1..160` chars, no control chars (nullable)
   - `pickupLatitude` / `pickupLongitude`: both null or both finite numbers in `[-90, 90]` / `[-180, 180]`
   - `dropoffLatitude` / `dropoffLongitude`: both null or both finite numbers in `[-90, 90]` / `[-180, 180]`
   - Reject half-pairs at DB, Go, and client layers.
2. Idempotent request intent check:
   - Replaying the same `requestId` with different access notes or coordinates MUST fail with `23505` / HTTP `409`.
3. Privacy & assignment boundary:
   - Unassigned Captain ride offers (`captain_list_rides` when unassigned) MUST NOT expose any of the 6 access/pin fields.
   - Assigned Captain, owning Customer, and active Operator receive all 6 fields via `mobility.ride_json(r)`.
4. Backward compatibility:
   - Existing 6-arg and 7-arg `mobility.request_ride(...)` SQL callers and OpenAPI clients omitting these fields continue to work seamlessly.
5. UI across all three roles:
   - Customer (`RidesPanel.tsx`): optional manual inputs for access notes and coordinate pairs, plus display on ride cards.
   - Captain (`CaptainRidesPanel.tsx` & `transport-directions.ts`): displays access notes and coordinates **only** on assigned rides; `rideDestination` prefers exact `lat,lng` when present.
   - Operator (`MobilityPanel.tsx`): displays access notes and coordinates on ride rows.

## Location selection

On native clients, offer map selection using the existing Expo Maps integration.
Android uses Google Maps and iOS uses the configured Apple Maps integration.
Selecting a point requires confirmation and does not request device location.
Manual coordinates remain available as an optional fallback and on Web.
Changing an address or service area clears that endpoint's coordinates and
access instructions. The other endpoint remains unchanged. A pending request
cannot be edited while its outcome is unresolved.
