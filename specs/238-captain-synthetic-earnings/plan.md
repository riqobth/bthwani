# Plan

## Reference and ownership

FleetOps at `a672cd15f38199ae8f32e392a54e08c24999613f` records finished-job pay and its calculation provenance in `server/src/Support/DriverPayCalculator.php`. `server/src/Models/DriverPayPlan.php` separates pay-per-job and visibility. `server/src/Support/DriverPay.php` excludes held amounts from payout. Adapt the immutable result and explicit eligibility. BTHWANI requires balanced ledger postings, captured agreements and independent Finance review. No source import or broader pay rules.

Inspect the current Finance ledger, `00130_platform_captain_cash_coverage.sql`, fulfillment claim and delivery transitions, and `00207_customer_order_qualification.sql`. The existing settlement allocates the entire order total. Synthetic compensation therefore posts against platform expense. No production rate is selected. Existing wallet funding and COD custody stay independently attributable.

## Implementation

1. Add versioned synthetic policy approval and immutable assignment terms in Finance. Use existing active Finance authorization and audit identities. Capture terms at claim under the order lock. Do not mutate historical assignments. Scope to explicitly enabled synthetic orders and currency.
2. Add distinct earned-rights accounting and receipt. Integrate verified delivery completion with the existing order transaction and exact replay identity. Lock accounts in stable order, bound arithmetic and persist balanced postings and receipt together. Recover by reading the original operation.
3. Extend COD reservation accounting to record the exact allocation across funded balance and confirmed earnings. Serialize against the same accounts and any payout holds. Release or collect the recorded allocation once. Preserve existing reservations and historical data.
4. Publish scoped OpenAPI and generated bindings. Integrate Captain readback and Operator policy/review surfaces in existing workspaces. Verify permissions, accessibility, loading, failure and retry with real HTTP and browser journeys.
5. Run focused database, concurrency and recovery tests, affected application checks, then required live and fast checks. Exercise migration upgrade and safe recovery. Record measured time, reference evidence and acceptance at #23.

## Consistency analysis

Product decisions 57–59 govern eligibility and custody. Decisions 62–63 govern payout reservations. The policy is synthetic and cannot authorize real money. No customer fee, Merchant amount, cash custody balance or unconfirmed payment is reclassified as earnings. All checks remain open until executed.
