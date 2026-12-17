# Recover one Store at a time

[CustomerHome](../../apps/customer/src/features/home/CustomerHome.tsx) loads account sections independently. [Market](../../apps/customer/src/features/discovery/Market.tsx) binds recovery to the signed-in scope and passes the selected review explicitly from the button. A press event cannot identify a review.

1. Resolve the selected journey by ID across the latest result and paged history. Exclude the latest by ID because these reads may finish on opposite sides of a write.
2. Bind additional pages to the account and the first page’s last journey ID. A changed boundary invalidates appended pages. Stop offering another page after a short or empty response.
3. Read the original receipt before submitting a saved attempt. Keep the sibling Store independent. Closing the attempt acknowledges recovery and leaves the order lifecycle with Commerce.

[OpenAPI](../../backend/contracts/http/openapi.json) owns the wire shapes. [History SQL](../../backend/database/migrations/00059_checkout_journey_history_cursor.sql) orders by creation time and ID and resolves the cursor within one account. No additional client-side order ledger is needed.

Use one sqlc projection per existing role for both list and detail. Pull ordered lines through the same scoped read-only views as the header in one statement. Keep Store authorization and request-ID reconciliation at their current boundaries. Do not change the public contract, migrate data or remove historical orders.

Filter the existing authenticated Customer projection by lifecycle status: pending, accepted, and ready stay in progress; completed, rejected, and cancelled go into past orders. Preserve newest-first display, current actions, privacy boundaries and read errors. Keep the filter as local presentation state only.

The Customer receipt link uses the existing authenticated Commerce detail contract, GET /orders/{id}. Keep only the public numeric identifier in the location; never include recipient, proof or order payload in the link. Validate the returned identifier, reuse the existing customer order summary, and keep action commands on the normal order card. Scope the view by route and account, and preserve read-only automatic retry without retaining an unavailable snapshot.
