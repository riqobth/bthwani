# Acceptance review

The Inventory approval record is the durable owner of reason, approver and
signed difference. The history projection reads those records by Store and
physical stock, including shared offers. Movement basis provides a unique,
descending cursor even for unchanged counts. The read never modifies stock.
Old counts without approval evidence remain in movement history; no reason or
approver is inferred for them.

Fleetbase Pallet `d1b07c89564fca3616e258a9166c5d008cf1a851`
[`server/src/Models/CycleCountItem.php`](https://github.com/fleetbase/pallet/blob/d1b07c89564fca3616e258a9166c5d008cf1a851/server/src/Models/CycleCountItem.php)
and [`StockAdjustment.php`](https://github.com/fleetbase/pallet/blob/d1b07c89564fca3616e258a9166c5d008cf1a851/server/src/Models/StockAdjustment.php)
inform the separation of count evidence and adjustment history. BTHWANI
adapts the read to its existing Inventory approval records and Store owner
authorization. No upstream code was imported.

The isolated PostgreSQL fixture checks 22 approvals across shared offers,
cursor boundaries, branch scope, unauthorized access and read-only behavior.
The locked migration verifier passed 529 checks in approximately 375 seconds,
including upgrade and interruption recovery. The client history validator's
sampled 100x check caught 8 of 8 planted edits after adding invalid stock and
unit length boundary cases. Live and fast checks and Merchant Web export passed.

The focused HTTP and Chrome journey passed 135 checks in approximately
97 seconds. Central, branch and lot views reopened their recorded approvals.
Postman passed 6 requests and 24 assertions across the history and count
contracts. The first browser attempts exposed a stale build and an ambiguous
test locator; the final run used the corrected build and locator.

Native device acceptance remains unverified. CodeRabbit was not used because
external source disclosure was not authorized. Native navigation explained the
ownership and dependencies without Graphify. Spec Kit's installed CLI was
checked; the existing repository specifications were maintained without
initializing a competing constitution.
