# Plan

## Reference and ownership

Fleetbase Ledger at `c1c79e1ae4bd7d4a8cd2eaf3abfa144e70e8c31a` provides
atomic wallet withdrawals in `server/src/Services/WalletService.php` and
gateway reference and reconciliation status in
`server/src/Models/GatewayTransaction.php`. Reuse the ideas of atomic
accounting and original-reference lookup. BTHWANI owns independent Finance
approval, COD eligibility and confirmed-only settlement. No source import.

## Implementation

1. Inspect #237's payout lifecycle, provider adapter, cancellation fence and
   existing Merchant records, alongside #238's earned accounts, COD
   allocations and coverage locks. Establish a shared payout authority
   with role-specific eligibility and destination resolution. Preserve
   existing Merchant APIs, immutable evidence and provider references.
   Request IDs must be unique across both roles and cancellations.
2. Resolve the Captain through active identity and admission. Select the
   latest approved synthetic wallet version for the requested provider.
   Capture its identity and version with the request. Lock earned and payout
   escrow accounts in stable order. Check earned balance less active COD
   allocations before transferring to escrow. COD reservations use the same
   earned account lock. Only earned rights can enter payout escrow.
3. Preserve the safe combined balance limit across funded, earned and
   payout-escrow accounts. Include escrow in the internal capacity guard,
   while excluding it from COD coverage and available earnings. A hold or
   release must not lose capacity needed to restore funds after concurrent
   top-ups. Verify source-first postings and concurrent updates.
4. Reuse the shared Finance review, status and provider reconciliation
   path, with role-specific ledger postings and scoped receipt readback.
   Preserve immutable request, review, cancellation and result evidence.
   Reconcile the full original provider intent outside database transactions.
   Fence cancellation and submission under the same request lock.
5. Publish scoped contracts and generated clients. Reuse the Captain
   earnings/account workspace and Operator Finance review workspace.
   Show the amount, destination, captured status and recovery action.
   Keep separate pending commands per browser tab.
6. Verify migration and existing Merchant compatibility, concurrent COD
   and payout reservations, credit and release at capacity, provider
   interruption/restart and authorization. Exercise real HTTP, Web journeys,
   affected checks and required locked verification. Record results at #23.

## Consistency analysis

The Finance ledger owns writes. #238 records earned rights separately from
funded balance and consumes the allocated source on COD collection. #237
supplies the payout lifecycle and provider evidence. Existing payouts retain
their original beneficiary and destination. A synthetic payout is never
evidence of a real transfer. All tasks remain open until verified.
