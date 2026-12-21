# Operator order and delivery monitoring

Operators need to find orders across Stores, inspect their current state and see the delivery stage and assigned Captain reference. Provide a paginated, authorized read projection with exact order and Store lookup, status and delivery-stage filters. Keep customer identity, address, handoff codes and messages outside this projection.

Commerce owns order status and Fulfillment owns delivery assignment and custody. Ordinary Store orders use the existing offer and acceptance process. Manual selection is approved for local distribution of global shopping orders only. No global shopping lifecycle currently exists in the product, so this change does not authorize manual assignment of ordinary orders. Finance retains settlement and COD authority.

## Acceptance
- Active Operators can read bounded pages and exact matches. Other sessions cannot read them.
- Show current order and delivery states, currency and total, Store, timestamp and assigned Captain reference where present.
- Preserve filters and pagination when opening and closing details. Failures and empty results remain distinct.
- Verify database projection, authorization, pagination and the actual Operator journey.

Details initially show the selected page snapshot. Refresh the exact order from the drawer to read current state and reload its context. Failed or missing reads identify the previous snapshot and hide navigation actions until a successful read. Closing after a refresh reloads the list. No mutation is available in the detail drawer. Cash on delivery remains governed by Finance.

Show the published Store rating in the drawer with a distinct unavailable state. Completed orders can open the Finance workspace filtered by order ID. Settlement remains subject to the Finance queue, confirmation, permissions and receipt recovery. The overview links expired delivery offers directly to delivery monitoring.

An assigned Captain reference opens the existing Captain account workspace filtered by person ID. The account status and permitted management actions remain in that workspace. A failed account read must not display stale actions.

If an account update has an uncertain outcome, read the account list again and ask the Operator to review its current state before retrying. A failed read leaves actions unavailable.

The overview reloads expired-offer results when revisited or refreshed. A direct refresh is also available on the card. An expired session returns to authentication.

Links from Support and the overview open the matching order or delivery details after the authorized read. Closing the drawer keeps the filtered list available. Leaving the workspace closes the drawer. Support asks the Operator to finish or clear a draft before following its order link.

## Alternatives

A direct delivery-table read would duplicate Fulfillment's progress rules. A shared progress projection preserves those rules. Offset pagination can shift under new orders, so the list uses an ID cursor. State changes between reads remain visible on refresh.

Offer direct filters for pending store acceptance, ready deliveries without a Captain, and ready deliveries with expired offers. These shortcuts use the existing authorized status and delivery-stage filters. Preserve the ability to clear or edit filters and share the resulting URL.
