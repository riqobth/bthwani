# Plan

## Reference and ownership

Compare existing BTHWANI return inspection, evidence attestation, payment
hold and settlement before choosing the write boundary. Fleetbase Ledger at
`a2621691315e45a962f794b2939fea5ef6900d65` links processed refunds to reversal
journals in `server/src/Listeners/HandleProcessedRefund.php` and requires
refund rather than void for paid invoices in `server/src/Services/InvoiceService.php`.
Adapt linked compensating entries; no source import. The inspected reference
uses AGPL-3.0.

## Implementation

1. Establish the Finance calculation and authorization boundary for a
   synthetic fully inspected single-line order. Capture immutable original evidence and
   preserve historical orders without inferring missing terms.
2. Post a balanced linked refund in one transaction with stable locking,
   bounded arithmetic and a unique item receipt. Verify exact replay,
   concurrency and insufficient funds.
3. Publish scoped HTTP contracts and generated clients. Integrate explicit
   Operator confirmation and recovery and role scoped order readback.
4. Verify migration, real HTTP and browser journeys, permissions and durable
   readback. Record timing, reference decision and gaps in the owning issues.
