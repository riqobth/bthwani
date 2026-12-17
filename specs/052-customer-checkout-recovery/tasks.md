# Verification tasks

Use the synthetic Web qualification in [DEVELOPMENT](../../docs/DEVELOPMENT.md#continuous-live-development). The [runtime harness](../../tests/journeys/merchant-store-access/qualification/verify_dev.py) supplies signed-in fixtures and checks resulting stock and wallet balances.

| Step | Exercise | Expected evidence |
| --- | --- | --- |
| T01 | [Delivery browser](../../tests/journeys/delivery/delivery-browser.cjs) drops replies before and after commit. | Reload and account switch preserve the original intent only for its owner. |
| T02 | [Customer price browser](../../tests/journeys/catalogue/customer-price-browser.cjs) restores a two-Store review. | The first receipt is recovered once. The sibling has no order or stock movement. |
| T03 | Move that review behind twenty newer closed reviews and load the next page. | The original order ID and sibling closure render together, with zero new submissions or page errors at 390 px. |
