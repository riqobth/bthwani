# Plan

Add a header action to the Customer Store overview and share the existing
Store search state with a responsive dialog. Results open the existing offer
detail or options surface in the same native modal. The existing inline
search, catalogue eligibility and cart commands remain in place.

The [Tawseel audit](../../docs/audits/COMPETITOR-TAWSEELONE-2026-12-21.ar.md)
and supplied screenshot show a search action in the Store header. Fleetbase
Storefront revision `1b6c0b07a850e8253ec6609632b9af8165a0c3f5` provides header
search in `addon/components/storefront/page-header.hbs` and scoped search in
`server/src/Http/Controllers/SearchController.php`. Adapt the entry point to
the existing BTHWANI Store search and design system. Do not import reference
code or artwork. The reference search covers multiple types, while this action
uses the selected Store's published offers.

## Verification

Exercise keyboard focus, failed-read retry, selecting a linked offer, clearing
and closing in the Customer Web journey. Verify returning to search and loading
additional results. The existing cart and inline search remain usable.
Merchant and Operator own catalogue data and retain
their existing interfaces. Captain tasks do not consume this interaction.
Native device and screen-reader behavior require separate verification.

The focused `catalogue-public` Web journey passed 41 cumulative checks,
including 49 matching results, keyboard dismissal, retry and cart changes.
Customer type checking and Web export passed. The mobile-width preview was
visually inspected. `check:live` and `check:fast` cover the accumulated edits.

## Search thumbnails

Reuse the Customer discovery image loader and thumbnail in Store search.
Split requests into batches of at most 24 identifiers and retain the existing
image fallback. The synthetic Web journey in
`tests/journeys/storefront/search-images-browser.cjs` verifies 49 results,
image loading, request bounds and return to the original search.
