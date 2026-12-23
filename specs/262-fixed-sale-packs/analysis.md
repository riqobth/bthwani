# Design and acceptance

Existing Merchant calculations produced a free text label and discarded the
measurement. The new creation command validates the canonical label, exact
integer pack count and exact price in minor units. The stock identity stores
the measurement; existing offer and order unit snapshots continue to carry
the immutable canonical label. The existing integer stock writer remains the
authority. A repeated creation uses the original intent, even after later
stock or price edits. Existing unmeasured offers cannot be adopted by replay.

Fleetbase Pallet `d1b07c89564fca3616e258a9166c5d008cf1a851`
[`server/src/Models/ProductVariant.php`](https://github.com/fleetbase/pallet/blob/d1b07c89564fca3616e258a9166c5d008cf1a851/server/src/Models/ProductVariant.php)
and [Product.php](https://github.com/fleetbase/pallet/blob/d1b07c89564fca3616e258a9166c5d008cf1a851/server/src/Models/Product.php)
expose unit and dimension data. Shipping dimensions do not establish sale
pack identity. BTHWANI retains its fixed pack calculator and adapts the
responsibility to its own stock and order boundaries; no upstream code was
imported.

Fresh design and structural reviews identified legacy unit edits, request
replay and checkout snapshots as risks. The new identity is assigned only
during creation; legacy units are never inferred. The existing edit function
returns a conflict for a changed unit and a stock trigger protects other
writers. Pack quantity and price remain editable in whole packs. Original
request intent survives changes. The canonical label is included in existing
order snapshots. Variable fulfillment, historic conversion and changing an
existing pack size remain unaccepted.

## Verified evidence

The locked migration verifier passed 533 checks in approximately 363 seconds.
A separate fresh PostgreSQL run checked creation, whole-pack checkout, stock
reservation, cancellation and retry in approximately 24 seconds. The full
verifier's pack fixture also passed authorization, replay and unit guards.

The focused shared catalogue HTTP/Chrome journey passed in approximately
54 seconds, including a lost creation response and recovery using the same
measurement and request identity. Merchant, Operator and Customer Web exports,
Go tests, client tests, live/fast and affected type checks passed. Native
devices remain unverified.

100x sampled eight arithmetic and identity mutations; all eight were caught.
The first automatic sample caught 5/8; its three survivors changed only
TypeScript type declarations. The explicit behavioral sample is reproducible
with `100x verify mutate fixed-sale-pack-conversion --edits tests/journeys/catalogue/fixed-sale-pack-mutations.json --jobs 2 --timeout 15`.
CodeRabbit external review was not used because private source disclosure
was not authorized. Spec Kit specifications were kept in sync. Graphify was
unnecessary for the scoped source relationships.
