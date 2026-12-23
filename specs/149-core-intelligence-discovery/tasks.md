
## Editable budget proposal

- [x] Suggest and validate reviewed quantities using exact minor units.
- [x] Apply only on explicit confirmation and reject changed cart terms.
- [x] Preserve the previous cart when checkpoint storage is blocked.
- [x] Verify unit tests, live/fast checks, Web builds and Chrome interaction.

All four Web builds and live/fast checks passed. Shared Catalogue Chrome
qualification passed 11 checks, including over-budget edits, blocked storage,
retry, cart update and no order submission. An independent review identified
the checkpoint failure case and the corrected behavior was verified in Chrome.
The first browser attempts needed a fresh build and a corrected fixture price.
Native device acceptance remains unverified. The proposal covers the current
Store cart and merchandise prices. Delivery fees and discounts are excluded.

## Marketplace barcode discovery

- [x] Implement consent-scoped public barcode projection and bounded contract.
- [x] Add Customer search, pagination, retry and Store navigation.
- [x] Validate client input and response ordering.
- [x] Verify SQL consent withdrawal, HTTP validation and cursor behavior, and
  Chrome retry and Store navigation. Focused qualification passed 106 checks.
- [x] Run live and fast checks and the Customer Web build. Live took 27 seconds
  and fast took 7 seconds. The mobile device journey remains unverified.
