# Operator order item snapshots

An authorized Operator can inspect the purchased items in the order drawer without leaving the order. Commerce owns the immutable item snapshots. Show the original title, unit, quantity and prices, including for products later changed or removed from sale. Do not expose customer identity, address, payment instruments or custody proof.

Read only on opening a detail. Recheck Operator access on each request. Return the exact requested order ID, with at most 50 lines. Missing orders, denied access and unavailable data have distinct states. Never substitute current catalogue prices. Closing or changing the drawer discards pending results.

Verify authorization, missing orders, snapshot values, response boundaries, client validation and browser recovery. Existing order totals may include discounts, so do not infer a total by summing lines.
