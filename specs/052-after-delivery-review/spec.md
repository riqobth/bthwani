# Request a review after delivery

Owner: [Store Order lifecycle #52](https://github.com/riqobth/bthwani/issues/52).

A Customer can report a missing, wrong, or damaged item from a completed order
receipt. One durable, attributable request is attached to the original order.
The current Merchant can see and acknowledge that request from Store Orders.
An acknowledgement is neither an approval of a return nor a promise of a
refund. No custody, stock, order, or money transition is introduced.

- Only the current owning Customer can submit, and only for a completed order.
  The same reason retries exactly; a different reason cannot replace it.
- Only the current scoped Merchant can acknowledge; repeats preserve the
  original acknowledgement. Unauthorized calls neither reveal nor change it.
- Both actors see server-owned readback after refresh and after a lost reply.
  No free text, contact details, media, reason inference, deadline, or funds.
- Existing clients and order payloads remain unchanged without explicit opt-in.
