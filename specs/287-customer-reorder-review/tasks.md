# Tasks

- [x] Implement review and safe cart merge.
- [x] Connect order history and receipts.
- [x] Verify unit and browser review journeys.

## Evidence

The live check passed lint, client tests, workspace checks and affected typechecking in approximately 13 seconds. All four web builds passed. The focused order-history Chrome qualification passed 43 checks in approximately 69 seconds, including opening a fully loaded review without creating an order. Unit tests cover changed offers, missing stock, quantity limits, currency conflicts and existing cart terms. A subsequent Chrome run passed 43 checks in approximately 70 seconds and confirmed the reviewed items into the Store cart without creating an order. Native acceptance remains unverified.

Typed fixed-pack history now displays the captured total measurement in
reorder review. Shared Catalogue Chrome qualification passed 11 checks,
including the historical measurement in the actual review. Customer Web
build and live/fast checks passed. Historical untyped items remain unchanged.

Customers can now choose the quantity for each reviewed offer, including
when current stock is below the historical quantity. The suggested amount
is bounded by available stock. Confirmation checks the existing cart and
rejects invalid or excessive quantities. Changed terms remain visible
alongside a stock shortage.

Live/fast checks and the Customer Web build passed. Shared Catalogue Chrome
qualification passed 11 checks with a real stock reduction, invalid quantity
rejection and confirmation into the cart. The first browser run left the
synthetic stock reduced for a later bundle test. Restoring its fixture stock
resolved the failure. Cleanup was verified.

Reorder now reads only the historical offer IDs in one bounded request.
The shared public projection preserves publication, pickup and saleable stock
rules used by catalogue pagination. Missing IDs remain unavailable.

Live/fast checks, all four Web builds and 11 Shared Catalogue Chrome checks
passed. The browser verifies one lookup for the historical item. Locked
PostgreSQL qualification passed 566 checks in approximately 370 s, including
publication, scope, pagination equivalence and private function privileges.
Go handler tests cover invalid combinations and unpublished Stores. A fresh
read-only review found no blocking issues. The first browser attempts needed
fresh Web builds and a stable category-dialog locator. Cleanup was verified.
Postman was assessed and adds no distinct evidence beyond the real browser
HTTP request, Go boundary tests and PostgreSQL fixture for this lookup.

The suggested addition now subtracts the quantity already in the cart.
An incompatible or full cart line is excluded from the review selection and
explained in place. Explicit confirmation still validates the merged cart.

Focused reorder tests, live and fast checks, all Web builds and the real
Shared Catalogue Chrome journey passed. The browser reopened the review with
the available stock already in the cart and verified confirmation was disabled.
The first browser run stopped on a stale Operator bundle. Rebuilding the Web
targets resolved it. Owned test resources were removed. Native UI remains
unverified.

An open review now discards stale offers on background and refreshes on
foreground or explicit request. Failed reads disable confirmation until a
successful retry. Selection and entered quantities remain available for review.
The browser qualification exercises failed refresh and real stock withdrawal
and restoration while the review remains open.

Chrome qualification passed 11 checks in approximately 74 seconds, including
failed refresh, stock withdrawal and restoration, background dismissal and
reopening after a delayed response. Live/fast checks and affected Web exports
passed. The board normally unmounts on background, so reopening starts a new
review. The review also fences in-flight reads during batched lifecycle events.
Two runs stopped later in an unrelated Operator category retry; a subsequent
complete run passed. Physical native behavior remains unverified.

- [x] Review measured-order rates and availability before opening the Store.
- [x] Verify failure, changed rate and navigation without creating an order in
  the measured Customer Chrome journey.
