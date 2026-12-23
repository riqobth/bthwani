# Synthetic platform Captain Cash Out

## Outcome

[Finance #23](https://github.com/riqobth/bthwani/issues/23) owns beneficiary
settlement and Cash Out. Owner decisions 57–59 and 62–63 require separate
earnings, COD coverage, custody and payout rights. A platform Captain can
request a synthetic payout from confirmed, unspent delivery earnings and
follow its review and reconciliation in the Captain workspace.

## Scope and authority

Reuse the Merchant Cash Out lifecycle from #237 and confirmed earnings from
#238. Only platform-managed Store delivery earnings qualified by Finance
are eligible. Store-affiliated Captain earnings, rides, parcels and actual
provider activation remain separate decisions. Wallet top-ups, pending
earnings and COD custody are ineligible for payout. No real money moves.

The Captain selects an approved synthetic wallet and enters an amount.
Show available earnings by currency, active COD reservations and existing
payouts. Finance determines eligibility under the account lock using the
confirmed earned balance less its active COD reservations. Previously
consumed COD amounts are already deducted from earned balance. Do not
subtract them again. Funded balance cannot make an otherwise ineligible
payout eligible.

Reserve eligible earnings in a Captain payout escrow and capture the
approved wallet version and original request identity. An authorized
Finance reviewer approves or rejects with a reason. The beneficiary cannot
review their own request, including when they also have Operator access.
Approval permits dispatch and reconciliation using the same provider
reference and exact captured intent. Confirmed success settles escrow.
Confirmed failure or rejection releases it. Pending and unknown outcomes
keep the reservation. A wallet replacement never redirects an existing
request.

An uncertain submission can be recovered by the original request identity.
Cancellation before submission fences a delayed request under the same
lock. If submission already committed, return the original receipt.
Separate tabs preserve their own unresolved commands. Keep durable readback
available for Finance reconciliation of already approved obligations when
the Captain is suspended.

## Acceptance

- Authorized active Captains can request only their own eligible earnings
  and approved destination. Wrong role, wrong currency, stale wallet
  versions, conflicting request identities and overdraw fail safely.
- Concurrent COD assignment and payout reservation cannot use the same
  earned amount. A payout cannot consume funded balance or pending pay.
  Release restores the exact earnings source and preserves COD holds.
- Review, dispatch and reconciliation enforce separate Finance authority
  and prevent self-review. The original provider intent and reference
  survive timeout, restart, repeat submission and wallet replacement.
- Rejection, confirmed failure, success and pending results produce the
  correct balanced ledger effects exactly once. Unknown results never
  release funds or create a second transfer. Verify integer limits and
  concurrent credit, hold and release at the combined balance boundary.
- Preserve existing Merchant payout behavior and historical evidence.
  Test cancellation races, suspension, unauthorized access and durable
  readback. Exercise actual HTTP and Captain and Operator journeys,
  including loading, failure, empty, recovery and accessible narrow layouts.
- Record reference comparison, measured verification and remaining
  acceptance at #23. Production provider activation and real financial
  terms require separate owner approval.
