# Plan

Add one read-only, Store-scoped aggregate at the commerce owner inside PostgreSQL with authorization in the database function. The function validates the 7/30-day window, computes all aggregates from `commerce.orders` and `commerce.order_items`, and is the single implementation behind both the existing `/stores/{id}/order-activity` compatibility response and the new typed `/stores/{id}/performance` contract.

Extend the OpenAPI contract, generated server bindings and API client with strict response validation. Replace the Merchant overview activity card with a period-aware performance panel using the BTHWANI design tokens and shared Expo components, including loading, error, empty, refresh and accessible period-selection states. Keep currency values formatted with `formatMoney` and label them as completed-order merchandise value, not settlement.

Verify authorization, period boundaries, multi-currency aggregation, top-item ranking, empty stores, revoked grants, contract validation, client parsing and the browser/UI journey.

## Open-screen freshness

Revalidate the existing scoped aggregate while the overview is open. Fence responses by Store, period and refresh, clear data on failure or background, and retry through the same owner read. Verify live changes and grant revocation in the Merchant browser.

The isolated Merchant browser journey checks a new completed order during an
open overview, a delayed response across a period change, revoked access and
recovery. The 100x bounded mutation sample in
`tests/journeys/navigation/merchant-performance-mutations.json` caught both
planted defects. Android and iOS Metro exports cover compilation only.
