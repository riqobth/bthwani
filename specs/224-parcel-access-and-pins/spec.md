# Spec 224 — Parcel Access Details and Required Map Pins

## Owner and reference decision

Owning issue: **#57 — Deliver independent courier and logistics service journeys**. Product requirements and owner-approved decision 67 require a selected pickup and drop-off pin for every new point-to-point parcel request. Both can be chosen on the map or entered manually. Device-location permission is not required.

Fleet-Ops reference revision: `fleetbase/fleetops@2a3f4214c397ed9978c8714888b3044866ced628`, `server/src/Models/Place.php` and `server/src/Http/Requests/CreatePlaceRequest.php`. Fleetbase combines address, access context and optional coordinates/geocoding. BTHWANI adapts the address and independent access-note model to its Logistics domain and keeps its existing manual/native map selection. BTHWANI enforces both pins because its owner-approved product requirement is stricter. No Fleetbase code or customer data is imported.

## Requirements

1. A new parcel request includes both finite coordinate pairs:
   - pickup latitude and longitude in `[-90, 90]` and `[-180, 180]`;
   - drop-off latitude and longitude in the same respective ranges;
   - omission, null, half-pairs, non-finite values or out-of-range values are rejected before durable creation.
2. Customer chooses each pin on the existing map picker or enters both coordinates manually. Changing an address or service area clears only that endpoint's pin and access note. Submission stays unavailable until both pins are valid. The flow does not request device-location permission.
3. Pickup and drop-off access notes remain independently optional, trimmed, and at most 160 characters. They remain private from unassigned Captain offers and visible only to the owning Customer, assigned Captain and authorized Operator.
4. Replaying the same request ID requires the complete original intent, including both pins and access notes. Changed valid intent conflicts and missing or invalid pins fail validation. Neither creates a second request.
5. The HTTP contract marks the four pin values required and non-nullable. The Go boundary explicitly checks JSON field presence and rejects JSON `null`; a generated numeric zero must not make an omitted coordinate appear present.
6. PostgreSQL's only runtime-callable parcel creation function is the 18-argument function. It requires both coordinate pairs. Remove the old 7-, 8- and 12-argument write overloads after migrating current callers. Version-pinned historical fixtures remain at their original migration versions. Do not add defaults or wrappers that bypass pin validation.
7. The six stored access/pin columns remain nullable for existing historical rows. Do not backfill, infer, geocode or fabricate historical coordinates. Existing Customer, assigned-Captain and Operator reads continue to return historical `null` values.
8. Customer, Captain and Operator parcel readback, quote, custody, proof and recovery contracts remain compatible with the new creation rule. Unassigned Captain offers still omit access notes and exact coordinates.

## Acceptance

- SQL proves valid zero coordinates are accepted, missing/null/partial/invalid pairs are rejected without a durable row, the old SQL overloads are absent, retries preserve exact intent, and historical nullable readback remains valid.
- HTTP proves omitted, null and partial pin pairs return 400 with no write; valid pins are durably returned and exact retries recover the same request.
- API-client validation rejects absent, null, partial, non-finite and out-of-range creation pins while response parsing still accepts historical nulls.
- Customer Web and native surfaces require both pins, preserve endpoint-specific clearing and manual entry, and retain no-location-permission behavior. Chrome verifies missing/partial prevention and successful submission through durable readback.
- Affected Customer, Captain and Operator journeys still preserve offer privacy, quoting, custody, proof, exception and unknown-outcome recovery.
- Native map interaction is accepted only with compatible authorized Android/iOS evidence; Web, API and SQL evidence do not substitute for it.
- The Web picker currently supports manual coordinates. Interactive Web map selection remains open until a map provider and its data, rights and operating terms are qualified and approved by the owner.
