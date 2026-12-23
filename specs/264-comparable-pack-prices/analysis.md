# Comparison and acceptance

The fixed-pack identity recorded in Inventory supplies the measurement.
Catalogue projects an exact price per 1,000 base units only when it is a
safe integer in the offer's currency. It omits legacy units, fractional minor
units and out-of-range results. Sale price and checkout snapshots are unchanged.

Fleetbase Pallet `d1b07c89564fca3616e258a9166c5d008cf1a851`
`server/src/Models/ProductVariant.php` and `Product.php` were compared in
spec 262. Their dimension fields do not define BTHWANI sale pack identity.
The existing typed pack is the authority. No upstream code is imported.

The Customer card and details reuse the existing typography and semantic
colors. The sale price remains prominent and the comparison identifies its
unit. Existing Expo components serve the shared Web and native renderers.
No new design tokens or controls were needed.

The focused Customer HTTP/Chrome qualification covers the card and details
with a published measured offer. Category and barcode journeys remain covered.
The public category Postman collection passed 3 cases and 7 assertions.
Customer, Merchant and Captain Web exports and affected typechecks passed.
Native devices remain unverified. External CodeRabbit disclosure was not
authorized.

The comparison sort groups by currency and measurement kind, orders exact
prices within each group and places offers without a comparison last.
It reuses the existing full-catalogue ordering and recovery flow.

Three seeded SQL mutations were caught in isolated PostgreSQL. The locked
migration qualification passed 537 checks in approximately 392 seconds.
