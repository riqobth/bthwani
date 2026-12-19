# Plan

Add one read-only, Store-scoped aggregate at the commerce owner inside PostgreSQL with authorization in the database function. The function validates the 7/30-day window, computes all aggregates from `commerce.orders` and `commerce.order_items`, and is the single implementation behind both the existing `/stores/{id}/order-activity` compatibility response and the new typed `/stores/{id}/performance` contract.

Extend the OpenAPI contract, generated server bindings and API client with strict response validation. Replace the Merchant overview activity card with a period-aware performance panel using the BTHWANI design tokens and shared Expo components, including loading, error, empty, refresh and accessible period-selection states. Keep currency values formatted with `formatMoney` and label them as completed-order merchandise value, not settlement.

Verify authorization, period boundaries, multi-currency aggregation, top-item ranking, empty stores, revoked grants, contract validation, client parsing and the browser/UI journey.
