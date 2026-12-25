# Plan

## Reference decision

Fleetbase Storefront `1b6c0b07a850e8253ec6609632b9af8165a0c3f5`
`server/src/Support/OrderPayments.php` distinguishes amounts paid, due and
refunded. Fleetbase Ledger models payer and payee separately in
`server/src/Models/Transaction.php`. Its summary does not establish BTHWANI's
atomic two-source hold and Captain coverage. Retain the existing Finance
ledger, order locks and custody owners. No upstream code is imported.

## Implementation steps

1. Capture and validate the exact split with checkout and agreement evidence.
2. Extend the fenced hold, release, Captain coverage and collection owners.
3. Verify and settle both sources atomically under the order lock. Define
   refund source evidence and reject unsupported cash return paths.
4. Expose typed contracts and role views; integrate review, recovery and receipt.
5. Run isolated migration, concurrency, HTTP and browser acceptance. Record
   remaining native or commercial limits with #23 and #52.
