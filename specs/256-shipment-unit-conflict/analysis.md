# Consistency analysis

The stock trigger already rejects unit changes while a shipment is open.
Catalogue currently reaches that trigger after updating the offer, causing
the HTTP handler to return 503. Its transaction rolls back, but the Merchant
cannot distinguish the restriction from a service outage.

The catalogue update locks stock before the offer. Dispatch takes the same
stock lock. Check outstanding shipments before writing the offer and return
the existing conflict result. Keep the trigger for other callers. Existing
shipment receipts, quantities and identities require no migration.

Graphify is unnecessary for this direct SQL call path. The existing design
and edit controls apply. The focused correctness risks are concurrent
dispatch, partial resolution, replay and unauthorized access. External review
services require separate disclosure authorization.

## Verification

The pre-fix PostgreSQL fixture raised "stock has outstanding shipments".
The corrected fixture passes, including partial resolution, price-only edits,
denial and subsequent unit change. The migration qualification passed 521
checks in approximately 365 seconds, including both lock orderings.

The focused HTTP and Chrome journey passed 14 checks. Chrome ran with its
sandbox enabled. The bundled Chromium could not start its sandbox on this
host, so the qualified Chrome channel was used. The journey verifies the
conflict message, shipment resolution and successful edit. Native interactive
behavior remains unverified.

Merchant Web build passed in 14.4 seconds. Live and fast checks passed in
approximately 14 and 12 seconds. The browser harness initially had a fixture
setup error, corrected before the passing run. The no-browser fallback also
exercises resolution and edit through HTTP.

The 100x correctness review used the failing baseline and PostgreSQL lock
tests for this SQL responsibility. The installed mutation runner targets
JavaScript and TypeScript, so it was not used to mutate SQL. Graphify and
new design primitives were unnecessary for this direct call path. External
review disclosure was not authorized.
