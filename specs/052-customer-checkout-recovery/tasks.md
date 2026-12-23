# Verification tasks

Use the synthetic Web qualification in [DEVELOPMENT](../../docs/DEVELOPMENT.md#continuous-live-development). The [runtime harness](../../tests/journeys/merchant-store-access/qualification/verify_dev.py) supplies signed-in fixtures and checks resulting stock and wallet balances.

| Step | Exercise | Expected evidence |
| --- | --- | --- |
| T01 | [Delivery browser](../../tests/journeys/delivery/delivery-browser.cjs) drops replies before and after commit. | Reload and account switch preserve the original intent only for its owner. |
| T02 | [Customer price browser](../../tests/journeys/catalogue/customer-price-browser.cjs) restores a two-Store review. | The first receipt is recovered once. The sibling has no order or stock movement. |
| T03 | Move that review behind twenty newer closed reviews and load the next page. | The original order ID and sibling closure render together, with zero new submissions or page errors at 390 px. |

Run the isolated qualification with `--order-readback-only`: place three two-line orders for two Customers, compare list/detail bodies and exact order, deny foreign orders/Store reads, and use PostgreSQL statement stats to verify one order-data statement per scoped list/detail rather than a statement per order.

In Chrome, view two orders belonging to the same synthetic Customer (one pending, one cancelled), switch between all, current and past, and ensure another account's order is never shown. Interrupt and recover the order read; preserve the chosen filter without presenting a false empty state.

Qualify the read-only order receipt in the existing Customer history Chrome journey: open a pending order, reload its link while the orders directory is blocked, reject an invalid link, interrupt and recover the single-order read, and switch accounts on that same link. Assert no command controls or foreign/private snapshot. Unit-test exact IDs, response shape and status handling in the existing API client suite.

In the saved-address checkout journey, open the confirmed receipt from the completion view and verify its recorded destination before returning to the order list.

For a resumed two-Store review, continue the pending sibling through the
original request. Verify one receipt read and one order submission, both
outcomes in the review, and restoration of the sibling's stock on cancellation.

### Bounded basket readback

Store basket review reads the Store profile and only the offers in the cart.
Reopening a Store resolves cart items outside the first catalogue page using
the same bounded lookup. Missing offers remain unavailable and failed reads
can be retried. Explicit browsing, sorting and category requests retain their
existing catalogue behavior.

Live/fast checks and all four Web builds passed. Shared Catalogue Chrome
passed 11 checks and verified scoped basket readback. Catalogue Pages Chrome
passed 104 checks, including reloading a cart item beyond the first page.
The fixture comparison was updated to account for the detail-only indexing
flag and separately verify it. Both isolated runs verified cleanup.
