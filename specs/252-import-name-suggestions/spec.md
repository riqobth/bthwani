# Review catalogue matches by name

For valid import rows without a barcode, let the Merchant request suggested
catalogue variants by name. Show the product, brand and variant for review.
Never select a match automatically from a name. Existing offer updates still
require separate opt-in. Keep manual search available when suggestions fail
or do not match.

Reuse the authorized BTHWANI Store catalogue search and existing review owner.
Fleetbase Pallet Product.php at
4b2cb8c38454ea156955d5088e1aa4f93500e744 has product names and variants,
while server/src/Imports/ProductsImport.php only collects heading rows.
Adapt BTHWANI's existing scoped catalogue search. No source imported.
