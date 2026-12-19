# Catalogue CSV batch import

## Outcome
A Merchant reviews and selects multiple CSV rows and creates their Store offers in order.

## Acceptance
- Use the existing bounded CSV parser and individual creation receipts.
- Show each row's title, unit, price, currency and stock before confirmation.
- Stop at the first rejected or unknown outcome. Retry an unknown row with the same request identity.
- Recover the reviewed commands and confirmed progress after reload within the same authorized storage scope.
- Preserve confirmed rows and never claim an atomic batch.
- Keep existing single-row form entry available.
