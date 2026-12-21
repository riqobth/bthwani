# Operator order and delivery monitoring

Operators need to find orders across Stores, inspect their current state and see the delivery stage and assigned Captain reference. Provide a paginated, authorized read projection with exact order and Store lookup, status and delivery-stage filters. Keep customer identity, address, handoff codes and messages outside this projection.

Commerce owns order status and Fulfillment owns delivery assignment and custody. Ordinary Store orders use the existing offer and acceptance process. Manual selection is approved for local distribution of global shopping orders only. No global shopping lifecycle currently exists in the product, so this change does not authorize manual assignment of ordinary orders. Finance retains settlement and COD authority.

## Acceptance
- Active Operators can read bounded pages and exact matches. Other sessions cannot read them.
- Show current order and delivery states, currency and total, Store, timestamp and assigned Captain reference where present.
- Preserve filters and pagination when opening and closing details. Failures and empty results remain distinct.
- Verify database projection, authorization, pagination and the actual Operator journey.

Details show the selected page snapshot. Refresh the list to read current state. No mutation is available in the detail drawer. Cash on delivery remains governed by Finance.

Show the published Store rating in the drawer with a distinct unavailable state. Completed orders can open the Finance workspace filtered by order ID. Settlement remains subject to the Finance queue, confirmation, permissions and receipt recovery. The overview links expired delivery offers directly to delivery monitoring.

## Alternatives

A direct delivery-table read would duplicate Fulfillment's progress rules. A shared progress projection preserves those rules. Offset pagination can shift under new orders, so the list uses an ID cursor. State changes between reads remain visible on refresh.
