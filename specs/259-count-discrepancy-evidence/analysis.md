# Acceptance review

The prior count writers stored physical and held quantities but did not record
the reason or approving actor. An unchanged aggregate count also left its
movement revision valid. The Inventory command now records approval evidence
in the same transaction as the existing writer, and fences unchanged counts.
Direct runtime access to the old writers is revoked. Historical receipts can
still be replayed without adding evidence after the fact.

Fleetbase Pallet `d1b07c89564fca3616e258a9166c5d008cf1a851`
`server/src/Models/CycleCount.php` and `CycleCountItem.php` separate counting
from approval and apply discrepancies atomically. `StockAdjustment.php` records
the reason and quantities. The source and [audit guidance](https://fleetbase.io/docs/pallet/audits/overview)
informed the decision. BTHWANI retains its authorized Store owner workflow and
existing stock writers; no AGPL code was imported. Automatic approval and
delegated approval limits remain subject to an authorized policy.

The fresh EGM design review found that an unchanged count needed to fence the
old movement. The migration and SQL fixture now cover that case. PostgreSQL
checks cover authorization, changed and historical retries, central, branch
and lot counts. Merchant Chrome checks cover review, lost responses, recovery
and receipt display. The local Postman run passed 4 requests and 16 assertions.
The full locked migration verifier passed 527 checks in approximately 371
seconds. The final focused Chrome and HTTP run passed 119 checks in about
80 seconds; the Postman run passed 127 checks including its contract checks.
Merchant Web export, Go tests, and live and fast checks passed.
The sampled 100x check caught 8 of 8 planted edits after adding a nonzero
available balance case. Native device acceptance remains unverified.

CodeRabbit was not used because external source disclosure was not authorized.
Native navigation traced the relevant ownership without Graphify.
