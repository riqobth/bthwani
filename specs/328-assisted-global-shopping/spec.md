# Assisted global shopping and local distribution lifecycle

Owners: [#91](https://github.com/riqobth/bthwani/issues/91), with
[#23](https://github.com/riqobth/bthwani/issues/23),
[#52](https://github.com/riqobth/bthwani/issues/52),
[#55](https://github.com/riqobth/bthwani/issues/55) and
[#57](https://github.com/riqobth/bthwani/issues/57).

## Proposed bounded outcome

A Customer can submit an assisted global shopping request (external product
link, selected options and quantity). An authorized Operator reviews
availability, issues an itemized quote (product cost, international shipping,
duties/fees, local delivery fee, currency and expiry), and records customer
acceptance before any purchase is attempted.

Purchase execution, international receipt, local hub custody and grouped local
delivery assignment are tracked as separate durable stages with per-order
custody and settlement invariants. No real external purchases are authorized in
this scope; synthetic fixtures only.

## Separation from parcel transport

Assisted global shopping is **not** a parcel-transport request:
- Parcel transport moves an already-owned package between two addresses.
- Assisted global shopping adds external product sourcing, itemized quoting,
  explicit customer acceptance, purchase verification (including unknown
  purchase outcomes), international receipt and multi-stage custody.
- Only the final local distribution leg may reuse existing fulfillment and
  manual multi-order assignment owners.

## Rules and invariants

- **Explicit quote acceptance:** No purchase or payment hold occurs before the
  Customer accepts the exact current quote revision prior to expiry.
- **Expired quotes fail closed:** Late acceptance or changed terms require a
  fresh quote revision.
- **Unknown purchase outcomes:** Persist purchase intent before calling any
  external sourcing step; classify timeouts as `unknown` requiring explicit
  reconciliation rather than blind retry or cancellation.
- **Per-order custody and settlement:** Each global-shopping order retains its
  own captured financial terms, receipt evidence and settlement record — even
  when grouped for local distribution to the same Captain.
- **Grouped local assignment:** Manual multi-order assignment is authorized
  separately from nearby single-task offers, preserving independent order
  delivery confirmation and failure handling.
- **Privacy and scoped access:** External purchase references and internal
  sourcing notes stay Operator-only; Customer sees only itemized quote,
  stage status and delivery progress. Scoped `403` denials in Operator use
  `useOperatorScopedAccess`.

## Acceptance

- State-transition SQL and Go tests covering draft → quoted → accepted →
  purchasing → unknown/reconciled → purchased → received_hub →
  grouped_assigned → delivered/cancelled.
- Reject expired quote acceptance, tampered quote revision, duplicate purchase
  command and premature local assignment before hub receipt.
- Verify grouped local assignment preserves per-order custody, delivery code
  and financial settlement integrity.
- Verify Operator UI (`useOperatorScopedAccess`) and Customer Web journeys
  against synthetic fixtures without any real external purchase.
