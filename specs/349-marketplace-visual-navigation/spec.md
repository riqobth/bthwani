# Customer marketplace visual navigation

## Goal

Apply the observed Tawseel One navigation patterns to BTHWANI's Customer
marketplace and Store experience. The [audit](../../docs/audits/COMPETITOR-TAWSEELONE-2026-12-21.ar.md)
and the December 26 read-only Android walkthrough show a category rail, a
three-column category dialog, compact Store cards, image-led promotions and
horizontal product browsing. The walkthrough did not submit orders, change
account data or exercise authenticated write actions. It cannot establish
unseen behavior or precise layouts on other devices.

## Acceptance

1. Customers can reach every published discovery category and independent
   service from a horizontal rail or an accessible category dialog. Selection
   retains the existing destination and filter behavior.
2. Published product categories remain reachable without filling the home
   screen with a wrapping grid. Search, barcode, filters, refresh and paging
   remain available.
3. Store and product cards show authoritative availability, rating and prices,
   with separate accessible favorite, detail and cart actions. Missing images
   have a useful fallback. No distance, popularity or offer is invented.
4. Store categories can be selected from an inline horizontal rail. Full
   category loading, search, sorting and pagination remain available.
5. Check narrow and wide Web layouts, keyboard and accessible actions,
   empty/loading/error states, and the existing cart and navigation journeys.
   Preserve existing authorization, checkout and stock enforcement.
6. Manage real Store imagery through its owning domain and authorized
   applications before showing it to Customers. Record rights and publication
   state, with safe fallback and recovery.
7. Store Customers can open their private favorite offers and the most
   ordered available offers. Popularity counts completed orders in the last
   30 days. A failed write requires a fresh read before another attempt.
8. Switching between Store and product search preserves the query. The
   responsive header provides accessible shortcuts to order notifications,
   support and favorites. A narrow Store view keeps the invoice action
   available when the cart contains items.

## Scope of this delivery

These criteria cover discovery, Store browsing, the invoice entry point and
controlled Store media. They do not establish parity for checkout scheduling,
subscriptions, global shopping, tracking, account or every competitor state.
Existing transactional and support flows retain their own acceptance criteria.

## Published Store covers

Discovery cards show an image-led cover when published. The Store logo,
availability, rating, service methods and favorite action remain available.
Stores without a cover retain the compact presentation.

## Independent services

The Customer discovers وصل لي, نقل الركاب and الشراء من المواقع العالمية in
the platform-managed discovery categories. Each opens its existing service
journey. The account menu contains account actions and no duplicate service
links. The Operator controls category visibility, order and icons.
