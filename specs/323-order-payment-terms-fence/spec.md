# Order payment terms and recovery

[Commerce #52](https://github.com/riqobth/bthwani/issues/52) owns the order
projection. [Finance #23](https://github.com/riqobth/bthwani/issues/23) owns the
hold, ledger and payment attempt evidence.

## Outcome

A Customer pays only the order terms they reviewed. If the response is lost,
the Customer can read the outcome of the original request and explicitly retry
the same command while it remains valid. A changed order requires a fresh
review. The payment and cancellation journeys remain separately authorized.

## Scope

Extend the existing order-pay contract with optional `terms` containing the
reviewed order `revision` as a canonical decimal string, positive safe-integer
`totalMinor`, and three-letter uppercase `currency`. The Customer sends all
three with the original `requestId`. The Finance owner compares them with the
locked order before creating a hold. Order price, quantity, currency, coupon,
payment allocation and handover terms are captured at checkout. No amendment
workflow is introduced here. Any future financial amendment must lock the order
and advance its revision before it can be enabled. Financial terms cannot be
amended after a hold exists until an atomic adjustment and refund design is
approved. Release and settlement currently use the order totals.

The legacy request containing only `requestId` can read an existing active
hold without new postings. It cannot create a new hold without reviewed terms
and receives a conflict when no active hold exists. Existing clients can still
read orders and historical receipts. Deploy the compatible Customer client with
the server, and disclose the legacy write limitation. A legacy hold has no
recorded request identity. Do not invent one during migration.

Record successful fenced holds with their original request ID, order, Customer,
reviewed terms and hold entry. A matching retry returns the original hold only
while it is active. Conflicting reuse of a request ID, including for another
order, fails without a posting. A released or settled hold is never reported as
currently held. Existing entries and receipts remain immutable.

Provide an authenticated, Customer-scoped read of the original attempt by order
and request ID. It returns the stored terms, hold reference and current
`held`, `released` or `settled` state. A missing record is distinct from a
failed read and does not prove a request cannot still commit. Legacy holds
without a recorded request identity remain visible in the order projection,
with their exact attempt outcome marked unavailable.

The read returns 200 with state `absent` and null terms and entry IDs when
the authorized order has no matching attempt. An unowned or unknown order
returns 404. Missing routes and failed reads never establish absence.

## Acceptance

- Reject malformed or partial terms, changed revision, amount or currency,
  foreign ownership and ineligible tender or order state before any debit.
- Serialize conflicting request IDs and order writes. Concurrent identical
  requests create one balanced hold. Conflicting reuse across orders creates
  at most the first authorized hold.
- Preserve historical data and active-hold compatibility. Replay a matching
  committed request without another posting. Never report a released or
  settled hold as active.
- Reconcile a lost response by the original attempt and terms. Preserve the
  checkpoint through failed reads and reloads. Retry only after explicit
  confirmation and a current matching order read.
- Verify authorization, changed terms between read and write, concurrent
  cancellation and settlement, restart, and durable readback through SQL,
  HTTP and the Customer Web journey. Record native acceptance separately.
