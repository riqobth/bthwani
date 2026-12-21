# Shared catalogue identity

Issue [#24](https://github.com/riqobth/bthwani/issues/24)

## Requirements

- Operators manage shared products and variants, including GTIN corrections and linked Store visibility.
- Merchants search shared variants, create independent Store offers, or explicitly link an existing private SKU after checking its identity.
- Private products remain private. Prices, units, stock, reservations and historical order snapshots retain their existing owners.
- Reject conflicting GTINs and duplicate Store links. Never merge by name. Preserve original creation receipts and audit shared identity changes.
- Retry uncertain creation with the same request ID. Preserve existing private and shared offer workflows.

## Design

The Catalog domain owns shared product and variant records. Store products reference a shared variant or retain their private title. Existing Store SKUs, offers and Inventory stock remain in place. Shared corrections advance affected offer revisions. The forward migration records explicit links and preserves prior data.

## Implementation and acceptance

- [x] Add shared identity, authorization, audit, linking and conflict handling.
- [x] Expose OpenAPI operations and generated clients.
- [x] Add Operator catalogue and Merchant search, creation and linking controls.
- [x] Exercise two Stores, permissions, GTIN conflicts, revisions and replay in SQL fixtures.
- [x] Run the shared catalogue browser journey, Web builds, fast checks and the locked migration verifier.
- [x] Verify order snapshots and independent stock after shared identity corrections in PostgreSQL.

Candidate review by Operators and promotion of private product descriptions or imagery require a separate consent and ownership design. No private data is automatically published.
