# Plan

The existing Customer detail sheet presents one offer. The Store catalogue
already links some variants to `catalog.shared_products` through
`catalog.shared_variants`. Extend the existing public Store item read with an
optional related-offer cursor, and reuse the canonical saleable projection.
Store browsing also reports whether another saleable offer shares the
identity, so the card can open the options sheet before adding.
No prices, stock, or product identities are inferred from text.

The Tawseel options sheet supplies the interaction reference. Fleetbase
Storefront revision `1b6c0b07a850e8253ec6609632b9af8165a0c3f5` is the
previously inspected commerce reference. Existing BTHWANI catalogue ownership,
publication and cart commands are retained. Private products have no variant
grouping relationship. Merchant and Operator catalogue editing remain owners
of identity and offer changes.

## Consistency analysis

The anchor and all returned offers must be saleable in the same published
Store. The SQL owner resolves the shared product and reuses the same public
projection as the normal Store catalogue. The HTTP and client enforce the
same cursor bounds. The first page includes the selected offer and subsequent
cursors exclude that offer. Cart writes retain the selected offer's original
ID. The options indicator uses the same public eligibility projection.

## Interaction and evidence

The earlier Store card offered direct addition and a separate detail view.
Choosing a different size required finding the other offer in the catalogue.
The options action now opens the choices in one tap, followed by one tap to
add the selected offer. No manual fields are required. Single offers retain
their direct add action. A failed read offers retry and leaves the cart intact.

The sheet uses the structured product title and variant label supplied by the
catalogue. It displays the sale unit, price and available stock for each offer.
The Customer Web journey covers selection, retry, quantity changes and removal.
The Merchant and Operator Web catalogue journey covers the owners of shared
product and variant creation. Captain tasks do not consume this public read.
Native device behavior and screen-reader testing remain unverified here.

## Verification

The focused `catalogue-public` and `shared-catalogue` Web journeys passed with
49 cumulative checks, including Customer option recovery and cart identity,
Merchant catalogue editing and Operator shared catalogue review. SQL fixtures
exercise publication, Store isolation, stock, private offers, pagination and
function grants. The full isolated migration qualification passed 680 checks.
Customer type checking, the Customer and Merchant Web exports, the Operator
Web build, the focused Go packages and `check:live` and `check:fast` passed.
The isolated environments and their owned volumes were removed.
