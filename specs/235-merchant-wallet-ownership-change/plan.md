# Plan

Reuse the provider proof, explicit Finance reviewer grant, immutable decision
and recovery patterns from [234](../234-wallet-ownership-change/spec.md).
Finance owns the external binding and its version. Identity and Merchant
admission establish the active account owner. Capture the Merchant ID and
person identity together, and recheck both at the owning operation. Use the
shared person lock and the existing reviewer authorization and proof checks.
Coordinate concurrent changes and preserve original bindings without allowing
a provider wallet to be reassigned to another person.

Use the existing Merchant account workspace for requests and readback, with an
entry available before selecting a Store. The Operator Finance workspace
reviews pending requests with an explicit staff attestation. Reuse the existing
provider adapter and recovery contracts, including latest-per-provider
readback. Keep customer and Merchant authorization distinct even when one
person has both roles. The initial synthetic binding is provisioned by the
isolated fixture owner after synthetic verification.

The synthetic transfer protocol does not identify the beneficiary role.
Consequently, a provider wallet is bound to one role and person in the shared
registry. A future protocol may support shared destinations only with explicit
verified purpose and account attribution. Lock the person before Merchant
admission on writes, matching suspension. Recheck proof expiry after any
contended ownership insertion and before recording a decision.

Fleetbase Ledger at `c1c79e1ae4bd7d4a8cd2eaf3abfa144e70e8c31a` provides provider
references in `server/src/Models/GatewayTransaction.php` and origin and payee
tracking in `server/src/Services/InvoiceService.php`. Its wallet model also
illustrates subject-scoped balances. These responsibilities do not establish
BTHWANI's staff-approved external wallet replacement. Retain BTHWANI's
Finance ledger and Merchant identity authority without importing code.

## Verification

- Prove account ownership across multiple Stores and denial for delegated
  employees, other Merchants, Customer-only access and suspended owners.
- Prove current reviewer grant, no self-review, bound unexpired proof,
  immutable intent, one pending request per provider and conflicting replay.
- Exercise concurrent requests and approvals, lost responses, account
  switching, provider failure and revocation during review.
- Preserve historical binding ownership and captured transfers. Check that
  replacement causes no ledger posting or payout, and new use of a retired
  binding is rejected.
- Verify OpenAPI and consumers, SQL authorization and privileges, and actual
  Merchant and Operator browser journeys including recovery and denial.

Real provider verification, production permissions, payout execution and
Captain onboarding remain outside this increment. A future payout must capture
the approved destination version when authorized and reconcile the original
provider reference after uncertain outcomes.

Use a non-key update lock on the Person to serialize wallet writes while allowing
reviewer foreign keys during reciprocal reviews. The next migration applies the
same lock to the Customer review function.
