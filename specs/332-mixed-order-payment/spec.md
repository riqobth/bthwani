# Mixed order payment

## Outcome

For an eligible Store, the Customer can review a fixed share from the internal
wallet and the remaining amount due at delivery. The Captain sees and collects
only the cash share. Finance settles the order once from both sources and keeps
the beneficiary allocation separate. Recovery preserves the original terms.

## Scope and ownership

This increment supports versioned synthetic preview agreements only. A new
`mixed` agreement mode requires platform delivery. It never activates a real
provider, changes an existing agreement, or infers a commercial rate. Commerce
owns the reviewed checkout and order; Finance owns the immutable tender split,
hold, cash reservation, custody, release, settlement and refund evidence.
Existing wallet and cash orders keep their original meaning.

## Rules

- The Customer supplies a positive integer wallet share less than the reviewed
  total. The cash share is the exact remainder. Both shares use the order
  currency and are bound to the canonical checkout request and captured
  agreement. A changed share is a conflicting replay. Cash risk confirmation
  follows the existing qualification policy under the Customer lock.
- Checkout does not debit money. The existing fenced payment command checks
  revision, total and currency and holds exactly the wallet share once. An
  insufficient balance does not silently change the split. Replays return the
  original evidence; conflicting inputs fail.
- A mixed order cannot be assigned until its wallet hold is active. Reserve
  Captain coverage for the cash share only. Collection records that share once;
  it cannot collect the wallet share again. Existing pre-custody cancellation
  rules apply and release only the held wallet share. Preserve vehicle and cash
  reservations and restore stock and coupons in the same transaction. The
  existing order lock serializes cancellation, collection and settlement.
- Settlement consumes the wallet escrow and cash clearing amounts exactly once
  and distributes the original total under the captured beneficiary terms.
  Verify actual postings and custody before accepting the source. Refunds use
  the affected line and actual source shares; do not credit cash as wallet
  funds without evidence of a cash return. Keep unsupported refund paths
  unavailable until their source evidence and policy are implemented.
- The payment command binds the reviewed total, revision, currency and both
  shares. Legacy payment commands cannot certify or create mixed holds. Readback
  checks the actual postings and custody. Customer, Merchant, Captain and
  Operator read the same immutable split and distinct payment states. Rejected,
  unknown and completed commands remain distinguishable. Native acceptance is
  recorded separately.

## Alternatives

Treating mixed as a full wallet or full cash order overstates the respective
ledger or Captain coverage. A second ledger would duplicate balance ownership.
Reuse the existing Finance postings and custody owners with an explicit split.
Automatic splitting without Customer review would change the payment consent.

## Risks and acceptance

Prove exact arithmetic, lock ordering, authorization, old clients, concurrent
holds and collection, cancellation, settlement and source-specific refunds on
PostgreSQL. Exercise the actual HTTP and affected application journeys, lost
responses and restart. Reject invalid or unapproved terms and preserve all
historical entries. No real payment service or production activation is in
scope. Throughput and physical devices require separate qualification.
