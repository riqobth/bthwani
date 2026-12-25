# Measured requested quantities

Owners [#24](https://github.com/riqobth/bthwani/issues/24),
[#52](https://github.com/riqobth/bthwani/issues/52) and
[#23](https://github.com/riqobth/bthwani/issues/23).

## Proposed bounded outcome

A Merchant can publish an explicitly typed variable-measure offer for one
shared Catalogue variant. A Customer can review and request an exact mass,
volume or length for central or selected branch pickup. A successful order
reserves that exact physical quantity and preserves the reviewed price and
quantity. Existing discrete and fixed-pack orders keep their current meaning.

The first increment admits one measured line, pickup, wallet terms and no
coupon. Delivery, cash, mixed baskets, partial measured fulfillment, changed
quantities and incremental charges remain unavailable for measured offers.
The existing non-measured journeys remain available. These restrictions are
enforced by the owning operation, not only the interface. Further increments
must qualify additional cases against the relevant owners.

## Problem and flow

A variable offer cannot be represented by a discrete item count or a fixed
pack. The Merchant publishes a rate per 1,000 base units. The Customer
chooses the amount and pickup location, reviews the exact payable total,
and submits one immutable request. Commerce reserves physical stock and
Finance captures the reviewed terms. A lost response is recovered with the
same request identity.

## Risks and limits

Stock movement must not invalidate unchanged commercial terms. The order
owner locks and rechecks live stock, while a separate terms revision fences
price and availability changes. Pin the reviewed pickup destination at
commitment and preserve it for replay. Treat measured sales as physical base
quantities in reporting. Shared stock can contend under load, so concurrent
correctness tests do not establish throughput. Partial fulfillment and
refunds need separately approved allocation rules.

## Rules

- Stock and lot balances for a variable offer use integer grams, millilitres
  or millimetres. The immutable typed stock identity determines the base
  unit. Text on an existing offer never establishes a measurement.
- The offer rate is in minor currency units per 1,000 base units. Calculate
  the requested amount with exact integer arithmetic. Reject a fractional
  minor unit, an out-of-range amount, a nonpositive quantity or insufficient
  eligible stock. Zero price remains distinct from a missing price.
- The Customer reviews the typed quantity, pickup location, price basis, rate, currency and
  exact total. Commitment checks those reviewed terms against the locked
  offer. A changed commercial term requires a fresh review. No additional payment or
  fulfillment quantity is authorized by an earlier review.
- Preserve an immutable measured line snapshot containing the typed request,
  base amount, price basis, rate, currency and offer revision. The legacy
  order-line projection is one priced sale lot with the exact total and a
  label containing its requested measurement. Its quantity of one is never
  the physical stock demand. Existing financial readers may use the priced
  total. Inventory uses the captured base quantity and stock unit.
- The existing stock reservation and lot allocation owner records the exact
  physical demand. Cancellation releases it once and completion consumes it
  once. A branch request resolves to that branch's stock. Stock and offers
  are locked in the established order. Expired lots cannot fund a sale.
- An original request can be replayed only with the same identity and reviewed
  terms. Replay reads the immutable snapshot even if the offer later changes
  or is disabled. A changed request conflicts. Legacy checkout cannot buy a
  variable offer or replay a measured receipt as a discrete order.
- Legacy reads must not present a rate as a per-item price or a base balance
  as a count. Use explicitly typed read contracts for variable offers and
  measured order lines. Audit public, Merchant, barcode, stock, order and
  Finance consumers before activation. Existing historical rows are unchanged.
- Provide authorized typed rate and availability updates with revision
  checks and recovery. Legacy offer and stock edits must reject typed stock,
  including aliases and branch children. Typed stock operations retain the
  existing Inventory owner and require explicit base units.
- Full wallet hold, settlement and eligible full refund use the captured
  exact amount. Partial measured-line refund or inspection must fail closed
  until physical inspection and amount allocation have their own approved
  contract. No refund or cancellation may alter the original snapshot.

## Acceptance

- Exercise exact arithmetic, zero, fractional minor units, overflow and
  quantity bounds. Verify shared stock, branch resolution, FEFO and expiry.
- Reject changed pickup addresses, cross-Store selections and tampered
  amounts. Recover a committed request after a lost response and verify
  durable readback without repeating its effects.
- Verify two concurrent customers can buy against unchanged terms when
  stock suffices, while insufficient stock and changed rates are rejected.
- Verify measured reporting aggregates different requested amounts in the
  same base unit, separately from discrete item counts.
- Verify stale review, changed request, repeated requests, concurrent
  reservation, cancellation and consumption without duplicate effects.
- Verify legacy entry points cannot buy or replay measured offers, old
  contracts do not misrepresent them, and historical orders remain readable.
- Check every public and owner projection, barcode, search and stock path.
  Deny legacy edits to typed root stock, aliases and branch stock. Verify
  authorized typed updates, revision conflicts and original-command recovery.
- Verify wallet hold, settlement and full refund use the exact snapshot;
  unsupported payment modes and partial measured refunds are denied.
- Qualify SQL, API, affected client and Merchant/Customer journeys together
  before enabling the capability. Native acceptance remains separately scoped.
