# Variable fulfillment implementation plan

The product behavior is in [PRODUCT](../../docs/PRODUCT.md#commerce-stores-and-fulfilment).
The transaction and ownership contract is in
[ARCHITECTURE](../../docs/ARCHITECTURE.md#variable-measure-order-adjustments).
This work remains open for [#24](https://github.com/riqobth/bthwani/issues/24),
[#52](https://github.com/riqobth/bthwani/issues/52) and
[#23](https://github.com/riqobth/bthwani/issues/23). No variable fulfillment
path is enabled by this plan.

## Implementation sequence

1. Add immutable proposal, decision and request receipts at Commerce. Bind
   the reviewed payload to the current order, Store grant and payer. Expose
   proposal and acceptance readback in Merchant and Customer.
2. Add Inventory adjustments to the existing reservation and lot history.
   Fence expired lots and concurrent stock movements. Verify release and
   cancellation against the accepted quantity.
3. Add the effective economics projection and route every affected Finance
   and Promotions reader and writer through it. Preserve captured terms and
   original postings. Record exact balanced deltas for held funds and
   explicitly accepted mixed shares. Reject unsupported refund, coupon or
   allocation combinations before acceptance.
4. Serialize acceptance with fulfillment offers, assignment, cancellation
   and payment. Verify the order of locks against the existing writers.
   Do not change an already assigned or collected obligation.
5. Verify the integrated Customer, Merchant and Operator journeys with
   synthetic data. Keep the capability disabled until all applicable paths
   pass.

## Acceptance cases

- Increased, decreased and unchanged quantities, exact prices, zero totals,
  overflow, fractional minor units and a changed price revision.
- Insufficient stock or balance, expired lots, concurrent claims, revoked
  grants, stale proposals, wrong payer and assignment racing acceptance.
- Wallet, cash and mixed payment, captured coupons and commission,
  cancellation, settlement and full or partial inspected returns. Verify
  balanced postings and no duplicate stock or discount effects.
- Lost response before or after commit, replay of the same payload, changed
  payload under the same identity, and recovery after restart. Read the
  original result before any retry.

The prior design findings are recorded in the owning issues. The design
review was performed in the current context. An independent reviewer was
unavailable under the host delegation rules. Implementation, integrated
acceptance and any real commercial activation remain open.
