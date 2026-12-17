# Record and inspect a physical return

Owner: [Store Order lifecycle #52](https://github.com/riqobth/bthwani/issues/52).

After acknowledging a completed order's wrong-item or damaged-item report,
the authorized Merchant records which order line and how many units actually
came back, then records the observed condition. The Customer can see the
record on the receipt. No pickup is arranged, no return is authorized by the
system, and no inventory, payment, refund, or delivery status changes.

- Only the current Merchant for the same Store and order may write. Every
  line must be on that order, and received quantity cannot exceed the sale.
- One receipt and one immutable observed condition per line in this slice.
  Exact retries keep the first timestamps. Conflicting writes fail; no receipt
  or inspection can be overwritten. Record another line independently.
- Missing-item reports do not support physical intake. No inspection before
  a receipt, no text/media, no deduction from the original order.
- Customers and Merchants see scoped readback. The legacy report and order
  responses are unchanged unless a client explicitly asks for physical returns.
