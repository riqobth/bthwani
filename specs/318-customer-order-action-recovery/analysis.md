# Verification and boundaries

The focused `customer-order-action-recovery` journey passed 20 fixture checks
in 21.9 seconds with sandboxed official Chrome, PostgreSQL and the real API.
The browser covered an unreceived payment, retry with the same request ID,
committed payment with a lost response, unavailable readback, reload, account
switch and recovery after returning to the original account. It also covered
committed paid cancellation and unreceived cancellation retried with the same
revision. Database checks confirmed one hold and release, one stock release per
order, no financial entries for the unpaid cancellation and balanced postings.

Four focused compiled client tests, Customer TypeScript checking and targeted
Biome lint passed. Mutations allowing a changed payment revision or omitting the
environment from the storage key were both detected by the tests. The bundled
Chromium sandbox could not start on this host, so the documented Chrome channel
was used. Android and iOS device verification remains outstanding.

## Payment contract boundary

The client checks the original revision and amount before sending a payment.
The current payment API accepts a request ID without an expected revision.
An order can change between the read and the write. Current order totals are
captured at creation, and the financial owner locks the order and permits only
one active hold. Any future order-price or quantity adjustment must add an
atomic server-side terms or revision fence to payment before enabling that
adjustment. A changed unpaid revision remains in review until its outcome can
be established.
