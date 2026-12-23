# Variable fulfillment transaction proposal

This is a design proposal for #24, #52 and #23. It is not an enabled
fulfillment path or an approved change to financial terms.

## Scope and identity

Introduce an explicit variable-measure sale basis for newly created stock
only. Keep fixed packs and legacy units unchanged. Record kind, base unit,
rate per 1,000 base units, and price revision on the offer. Inventory balances
and reservations use integer base units for this new identity. Do not infer
a conversion from free text or reinterpret historic stock. Catalogue owns
the rate and Inventory owns the physical balance.

An order snapshots the requested base quantity, rate, currency, price basis
and calculated estimate. Each line retains the requested quantity forever.
A separate immutable proposal records actual quantities, the exact line
amounts, the total difference, the order revision and a request identity.
Reject fractional minor units and overflow until a rounding policy is
approved. The current exact-price function is the shared calculation.

## Transaction boundaries

The Merchant can propose only for an authorized Store order before custody
or payment collection. A proposal does not consume stock or charge money.
The Customer sees the original and proposed amounts and explicitly accepts
a particular revision. A stale proposal cannot be accepted. Decline leaves
the original obligation intact and offers the existing cancellation path.

Acceptance locks the order, affected stock rows in stable order, and Finance
accounts in stable order. Recheck permissions, order state, current proposal,
stock availability and payment state under those locks. Inventory changes
only the difference from the held reservation, including the existing
lot allocations, expiry eligibility and movement records. A reservation
currently has one row per order and stock, so calling reserve a second time
would violate its identity. Finance records an additional
authorized hold or release for the exact difference, with a unique posting
identity tied to the accepted proposal. Insufficient funds or stock rolls
back the entire acceptance. Cash can change only before collection and with
the same explicit Customer confirmation. Do not change completed custody.

The accepted revision supplies the payable total and settlement basis.
Cancellation releases all remaining obligations exactly once. Existing
fixed-pack orders and old ledger entries are never rewritten. Retry with
the original request identity and return the recorded result; reject changed
payloads. Unknown results are read back before another command is allowed.

## Work still required

Catalogue and Inventory need the new typed identity and guarded writers.
Commerce needs immutable snapshots, proposal and consent endpoints and
readback in Customer and Merchant. Finance needs balanced delta postings,
effective-total settlement and cancellation recovery for both tender modes.
Verify concurrent stock claims, stale proposals, insufficient funds, replay,
partial multi-Store outcomes and historical readback. Review lock ordering
against the actual writers before enabling the path. Native acceptance and
production data conversion remain separate.

## Independent review findings

The existing checkout multiplies integer sale quantity by unit price and
captures commission terms. Inventory holds one reservation per order and stock,
with separate lot allocations and movement records. Adjusting a held amount
requires updating all of these together under the Inventory authority.

Finance currently verifies original order totals for holds, release, cash
custody, qualification and settlement. Refund inspection and coupon redemption
also depend on the original amounts. Introduce one effective payable authority
and retain original snapshots. Reconcile all readers before enabling changes.
A Captain may already have reserved coverage before cash collection, so the
first supported proposal stage must precede assignment unless coverage
reallocation is implemented. Refund and coupon behavior require explicit
reconciliation, including partial quantities and integer divisibility.

Existing checkout locks person, stock and offer. Existing cancellation and
transition lock order, stock and Finance. Payment and settlement lock order
then sorted accounts. Do not acquire a person lock after an order lock or
an order lock after stock. Recheck authorization and obligations under locks.

The next implementation stage is a new typed sale identity and immutable
price-basis snapshot with historical compatibility. Subsequent stages add
lot-aware adjustments, balanced Finance delta postings, effective-total
consumers, consent and recovery. Unsupported combinations must fail closed
until their owning behavior is implemented and verified.

The independent design critic identified two blockers and three major gaps.
The proposal must fence against assignment and reserved Captain coverage,
not just collection. Serialize with assignment, cancellation and revocation.
Existing movement uniqueness and insert-time lot triggers cannot represent
multiple deltas. Design append-only, uniquely identified adjustment and lot
records with expiry checks, including release of expired allocations.

A single effective payable and line-economics authority must cover coupon
funding and reversal, captured commission, wallet and cash holds, settlement,
qualification and inspected partial refunds. Specify exact partial-return
allocation or reject unsupported combinations before commitment. Zero totals
need explicit handling. Persist request receipts bound to actor, order,
revision and payload, with globally unique request identities and readback
after loss or cancellation. Recheck current Store grants and Customer
ownership independently under the transaction locks.
