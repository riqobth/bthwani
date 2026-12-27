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

Customers choose from the active sites maintained in the Operator workspace.
The form may select a site from a matching product link and lets the Customer
choose or correct it. A new request requires an active site and an HTTPS link
to its configured host or its `www` alias. Other hosts need their own published
site entry. Disabling a site removes it from new requests. An identical retry
of a site-bound request returns its original result. Older requests without a
site are recovered by request key.

The Customer selects a saved delivery address or enters a one-time address in an
active service area. A map pin is optional, as in Store checkout. The request
retains an immutable destination snapshot and, for a saved address, its source
revision. Quote and consent bind to that snapshot. Editing the saved address
never silently changes the request.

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
- Verify saved-address ownership and revision, valid paired coordinates when
  present, and active area and city at capture.
  Concurrent edits, deletion and area deactivation cannot capture inconsistent
  data. Replays retain the original destination. Revalidate service availability
  at quote, consent and purchase. A historical request without a destination
  requires Customer attachment and a new quote before purchase.
- Customer reads its own full snapshot. Sourcing sees only the city and service
  area. Fulfillment may disclose the full snapshot only through its authorized
  assignment and custody lifecycle. Requests already in purchase or later
  without a snapshot require explicit recovery review.
- Verify Operator UI (`useOperatorScopedAccess`) and Customer Web journeys
  against synthetic fixtures without any real external purchase.

## Destination alternatives and risks

A live address reference can change after consent or disappear after deletion.
An immutable snapshot preserves the agreed terms and limits disclosure through
scoped projections. Historical addresses cannot be inferred reliably, so no
automatic backfill is performed. The Customer can attach a destination before
purchase and accept a new quote. If the captured area becomes inactive, the
request cannot advance. The Customer can cancel and create a new request while
no purchase is in progress. Later cases require authorized recovery review.

## Hub intake

An operator with the independent hub receipt grant can record the condition of
a purchased shipment against its verified purchase reference. The intake is
bound to the confirmed purchase attempt. Repeating the same receipt returns its
original result; a different condition or actor cannot replace it. Customers
see the stage without the internal reference or condition. Historical purchases
without verified evidence require authorized recovery.

## Site publication authority

The owner approves the assisted shopping journey and requires separate
authorization for supported sites. The Operator form defaults new sites to
inactive. An active Operator with the independently provisioned site publisher
grant can publish a site on creation or change or withdraw an existing site.
Runtime changes record the publisher and revision. Migration 337 withdraws
initial sites without recorded approval and records those withdrawals as
migration events. Existing site-bound requests retain their captured site name
and can replay after withdrawal. Publishing a site does not authorize a
purchase, payment, provider integration or commercial terms.

The Customer reads active sites from the shopping registry. The Operator uses
the same registry through the publisher-authorized write contract. The database
owns the grant check, revision history and request host validation. Replays
return the original published revision even if a later revision changed it.

Accepting arbitrary product links would bypass site selection. Allowing every
Operator to edit sites would couple daily sourcing to publication authority.
The separate publisher grant keeps those responsibilities distinct and requires
owner provisioning. The registry supports up to 100 entries. Writes serialize
against other site changes and retain revisions so a lost response can be
retried safely. Revoked publishers cannot replay writes.

Acceptance covers ungranted and revoked publishers, recorded migration and
publisher revisions, conflicting writes, replay after later changes, exact-host
matching, withdrawal for new requests and recovery of existing requests. Site
publication grants no purchase authority.
