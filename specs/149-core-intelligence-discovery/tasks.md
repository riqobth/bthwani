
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

## Merchant current order counts

- [x] Read all current counts from the authorized Commerce projection.
- [x] Replace page-based counts and link to the active order queue.
- [x] Verify multi-page counts, denial, refresh and browser recovery.
- [x] Verify the HTTP contract with three local Postman cases and 12 assertions.

The focused Merchant qualification passed 60 checks with Chrome and Postman.
It seeded 25 additional synthetic pending orders and verified the full count
against the bounded active page. The Merchant Web build and live/fast checks
passed. Native device acceptance remains unverified.

## Marketplace barcode qualification

The historical migration verifier also executes the marketplace consent
fixture at v240. Barcode assertions require v257, so they now live in
`backend/database/tests/marketplace_barcode_discovery.sql`, executed only
against the current schema. The current-schema SQL and HTTP recheck passed.

The marketplace barcode Postman collection passed two requests and eight
assertions. Migration qualification now applies every product migration before
allocating synthetic lock-probe versions. Full migration requalification is
recorded separately when complete.
## Complete basket comparison

- [x] Implement consent-scoped, bounded catalogue matching without exposing GTINs.
- [x] Add the typed read-only contract and Customer comparison with clear exclusions.
- [x] Verify missing and duplicate identities, consent, stock, currency, overflow and no writes.

The current PostgreSQL fixture verifies two-line matching and consent withdrawal.
The focused HTTP journey passed 108 checks, with 116 checks in the Chrome and
Postman run. Postman passed three requests and 12 assertions. The complete
isolated migration qualification passed 569 checks. Two seeded Go defects
were detected by the 100x verification check. Web build, live and fast checks
passed. Native device interaction remains unverified.

## Marketplace Store search relevance

- [x] Rank exact Store numbers and normalized names before other matches.
- [x] Normalize Arabic and Persian digits and canonical Arabic composition.
- [x] Verify deterministic ordering, filters, explicit sorting and empty results.

Live and fast checks and the Customer Web build passed. Chrome verified
the Arabic Store ranking and no-result state in the focused 109-check
qualification. Go tests cover decomposed Arabic search and stored titles.
The Go module tidy diff was clean.

## Merchant stock attention

- [x] Verify stock signal read time, failed refresh and recovery in Merchant Web.

- [x] Separate empty and low counts using the owner-provided signal.
- [x] Open the matching catalogue filter from each overview action.
- [x] Verify owner denial, counts and filtered navigation.

Merchant Web build and live checks passed. Chrome and the focused runtime
passed 13 checks with distinct empty and low offers. Native device interaction
remains unverified.

## Operator settlement attention

- [x] Prioritize and filter orders with missing captured terms.
- [x] Show the last successful queue read and preserve blocked settlement.
- [x] Verify refresh, filter recovery and unchanged ledger in Chrome.

Live and fast checks and the Operator Web build passed. The focused settlement
qualification passed 32 checks, including read-only attention and settlement
recovery. 100x detected both seeded ordering and filtering defects.

## Stock-review handoff freshness

- [x] Revalidate the owner catalogue on overview entry and before opening stock.
- [x] Verify delayed reads, newly added offers, denied access and recovery in the Merchant browser.

Merchant Web and live checks passed. The focused Chrome/runtime journey passed
7 checks in 13.51s, including failed handoff, grant revocation and recovery.
