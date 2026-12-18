# Customer Store catalogue browsing

## P1 — Browse a large Store

Given a Store with many offers, the Customer can browse bounded pages and see the total. Searching resets the page and preserves the cart.

## P2 — Compare offers

The Customer can order offers by name or price per offer. Prices in different currencies are grouped by currency and never converted. Equal values have a stable offer ID tie break.

## Acceptance

Search, ordering and page changes preserve cart quantities and checkout validation. Empty results remain distinguishable from an empty Store. Direct Store links and marketplace use the same screen.
