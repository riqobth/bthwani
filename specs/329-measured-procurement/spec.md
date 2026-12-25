# Measured supplier purchases

## Outcome

An authorized Merchant can order an exact physical quantity of a variable
offer from an active supplier, receive it in multiple deliveries to central
or branch stock, record a rejected delivery, and cancel the remaining amount.
The Merchant sees the original amount, received amount, remaining amount,
unit, delivery evidence and recovery status. A failed response is recovered
using the original command identity. This extends #24 and the measured stock
identity established in #326.

## Boundaries

Inventory owns purchase orders, receipts, rejection, cancellation and stock
movements. Catalogue identifies the immutable measured stock kind. The existing
supplier and Store access grants remain authoritative. Quantities are integers
in the typed base unit (grams, millilitres or millimetres); no conversion from
display text is inferred. A purchase does not create a payment, supplier
agreement or financial posting. Existing discrete purchases retain their
meaning and cannot write typed stock.

## Rules

- Review the active supplier, root stock identity, unit kind and unit epoch
  before creation. Recheck them under the owner locks. Exact replay returns
  the original order even when the supplier later becomes inactive.
- Each receipt binds the order, root stock, typed kind, quantity, reference,
  optional branch and optional lot. Serialize on the order and existing
  receipt namespace. Reject over-receipt, mismatched units, another order's
  receipt, and receipt after cancellation. Use the existing stock writer and
  movement ledger, including branch location and lot expiry checks.
- A rejection records a delivery observation without adding stock. Cancellation
  records the entire current unreceived remainder. Replays must match the
  original actor and input where the existing owner requires it. Do not
  reinterpret legacy orders as measured.
- Authorize reads, writes and replay against the current Store grant. Concurrent
  receipts and cancellation cannot overreceive or lose the durable result.
  Snapshot the immutable measured kind on the order. Separate legacy and
  measured history projections. Bind branch receipts to the root and actual
  location, and prevent direct stock receipts and purchase receipts from
  replaying each other's identity. Check the shared physical lot identity
  and expiry under the root lock, including lots received outside purchases.
  Unknown outcomes retain the original command; a retry never creates a
  second order or movement.

## Reference decision

Fleetbase Storefront `6d9ab8f91d26e007c7773f99b560737dd6a476f3`:
`server/src/Models/ProductInventory.php` and
`server/src/Models/InventoryMovement.php` separate location balances and
reasoned movements. The inspected models do not establish this supplier
purchase or exact base-unit receipt lifecycle. Reuse BTHWANI's existing
purchase, receipt, lot and stock owners. No upstream code is imported.
Shopify's [purchase order](https://shopify.dev/docs/api/admin-graphql/2027-01/objects/InventoryPurchaseOrder)
and [shipment receipt](https://shopify.dev/docs/api/admin-graphql/latest/mutations/inventoryShipmentReceive)
describe supplier orders and received quantities. Its hosted API and quantity
model cannot own BTHWANI's typed stock or recovery.

## Alternatives and risks

Treating grams as discrete units in the legacy API loses the measurement
contract. A separate stock ledger duplicates reservations and movements.
Adding typed entry points to the shared Inventory owner preserves the existing
ledger and protects legacy callers. Bounds remain the existing integer stock
capacity. Contention is serialized per order and stock; throughput is not
established by correctness tests. Unknown outcomes and revoked access must be
recoverable through authorized readback.

## Acceptance

Verify runtime-role permissions, exact replay and conflicting input, concurrent
partial receipts and cancellation, branch and lot evidence, overflow and
stock epoch changes. Verify old entry points reject measured writes and
discrete purchases still work. Exercise the typed HTTP contract and the
Merchant journey including restart and lost responses. Record native device
acceptance separately when a device is available.
