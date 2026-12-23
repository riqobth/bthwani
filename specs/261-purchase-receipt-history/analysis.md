# Acceptance review

The purchase order list shows received totals but could not identify the
individual untracked deliveries behind them. The lot list is a separate
catalogue view. Inventory now reads the existing order/receipt links, stock
receipt snapshots and optional lot metadata. The projection is scoped to the
current Store owner, offer and order. It pages by recorded time and request ID,
including ties. The branch label is the current branch name; the location
identity and receipt values come from the recorded receipt.

Fleetbase Pallet `d1b07c89564fca3616e258a9166c5d008cf1a851`
[`server/src/Models/PurchaseOrder.php`](https://github.com/fleetbase/pallet/blob/d1b07c89564fca3616e258a9166c5d008cf1a851/server/src/Models/PurchaseOrder.php)
records partial receipt activity. BTHWANI adapts the concept to its existing
purchase and Inventory records. No upstream code was imported. Rejections
and cancellations remain separate evidence.

The isolated PostgreSQL fixture covers 101 receipts, equal timestamps, cursor
boundaries, branch and lot evidence, foreign access and read-only behavior.
The sampled 100x validator check caught 8 of 8 planted edits after adding
quantity, branch and equal timestamp boundary cases. Live and fast checks,
Go, and Merchant Web export passed.

The focused HTTP/Chrome run passed 106 checks, including failed read retry,
refresh and invalidation after recording another receipt. Postman passed
2 requests and 8 assertions. The first 100x sample caught 5/8 defects; added
boundary cases brought the same sample to 8/8. Native device acceptance remains
unverified. CodeRabbit was not used because external source disclosure was
not authorized. Spec Kit's existing specifications were maintained; native
navigation explained the read dependencies without Graphify.

The full locked migration verifier passed 531 checks in approximately
379 seconds, including interruption recovery. The Merchant history resets
after a new receipt so an open history cannot remain stale.
