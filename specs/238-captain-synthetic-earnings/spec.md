# Synthetic platform Captain delivery earnings

## Outcome

[Finance #23](https://github.com/riqobth/bthwani/issues/23) owns the ledger and beneficiary rights. Product owner decisions 57–59 and 62–63 distinguish Captain compensation, cash coverage, cash custody and external payout. A platform Captain can see confirmed earnings from a completed BTHWANI delivery and use eligible unspent earnings as COD coverage without double spending.

## Scope and authority

Start with synthetic platform-managed Store deliveries only. Store-affiliated Captain compensation belongs to the Store agreement. Rides, parcels, tips, failed attempts and external payouts are separate decisions and journeys. No actual provider activation, rate, expenditure or commercial agreement is authorized by this specification.

Finance owns a separately approved synthetic compensation policy, with explicit currency, fixed minor-unit amount, funding party and immutable version. A privileged Finance action approves the synthetic version. No default amount is implied. For this increment the synthetic platform funds the amount through its expense account. The operator must see that funding choice before approval. This is test data, not a real commercial term. The customer delivery fee and Merchant settlement remain independent. Never derive Captain pay from either.

Capture the approved version, amount, currency and funding party when the Captain claims the delivery. Missing or mismatched terms block this synthetic flow with a recoverable reason. A reassignment creates a new captured intent. An abandoned assignment earns nothing. On verified delivery completion, credit only the assigned Captain once, with a balanced platform expense posting and immutable receipt tied to the order and assignment. Preserve captured terms through later policy changes. A complaint does not authorize a deduction.

Keep earned rights separate from wallet top-ups and COD custody. Extend COD coverage and collection to use eligible unspent confirmed earnings alongside verified funded balance. Reserve and consume the exact source amounts atomically. Exclude pending earnings and payout reservations. Existing obligations remain visible until reconciled. Do not use the order payment escrow already allocated to the Merchant and platform.

Expose a Captain earnings summary and order-level receipts in the existing Captain workspace, including pending, confirmed, COD reserved and available amounts where known. Operator Finance can manage and inspect synthetic policy versions and receipts with appropriate grants. Preserve original references and provide recovery after uncertain outcomes. External Cash Out for Captains remains a later increment.

For assignments made before the cutover without captured terms, Finance can
explicitly select a matching approved policy and record a reason for the original
assignment. A Captain cannot resolve their own pay. Preserve the original request
and reviewer, and accrue only after the same payment and fulfillment evidence is
verified. Exact order lookup remains available beyond the recent 100 records.

## Acceptance

- Enforce Finance approval and Captain identity, active assignment and Store isolation. Reject unauthorized, missing, invalid, mismatched or conflicting intent.
- Confirm exactly one balanced accrual on completed delivery with the captured amount and currency. Verify the actual payment and fulfillment evidence, including COD without pretending collection proves Merchant settlement.
- Reoffer, cancellation, retries, concurrent completion and changed policies preserve the correct beneficiary and amount. No credit for abandoned work or duplicate receipt.
- Race COD reservations and earnings use against payout reservations and other assignments. Prove no negative or double-used amounts, exact source readback, release and collection recovery.
- Verify safe integer limits, currency isolation, durable readback, existing balances and historical orders. No retroactive accrual from status alone.
- Exercise actual HTTP contracts and Captain and Operator journeys including empty, pending, failure and recovery states. Record applicable user-effort evidence and remaining gaps at #23.
