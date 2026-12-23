# Acceptance evidence

## Responsibility and reference

Inventory owns stock evidence, purchase unit periods and receipt enforcement.
The authorized Merchant chooses lead days, coverage and expected incoming.
The existing purchase workflow owns supplier selection, confirmation and durable
recovery. No purchase or stock mutation occurs while viewing advice.

Fleetbase Pallet revision 4b2cb8c38454ea156955d5088e1aa4f93500e744 was
inspected at server/src/Models/PurchaseOrder.php, PurchaseOrderItem.php and
StockTransaction.php. Its separate purchase and stock transaction records
support the existing BTHWANI ownership. BTHWANI retains its own records and
authorization. Expected arrivals are entered by the Merchant because the
current purchase contract has no promised arrival date. No upstream code
was imported.

## User effort

Merchant opens the existing stock detail and requests the estimate. Store,
offer, stock and unit are supplied by authorized context. Lead days require
entry, coverage defaults to seven editable days, and expected incoming requires
explicit entry including zero. The suggestion fills the purchase quantity
after a fresh read. The Merchant selects the supplier, reviews and confirms.
The existing manual path remains available when history is absent.

The first-use suggestion path adds an evidence request, two required input
fields, and a prefill action to the existing manual purchase flow. It avoids
manual demand arithmetic and quantity entry when reliable evidence exists.
Confirmation is retained for the financial and stock consequence. Stale
evidence resets the incoming assumption. A unit change after review rejects
a new purchase and clears its quantity. An unknown outcome retains the
original request for recovery. Shared offers reset the visible form.

Only Merchant renders this task. Customer, Captain and Operator do not use
the new evidence or change their journeys. Shared client type checks and
affected builds verify contract compatibility.

## Verification scope

- SQL covers scoped evidence, expired lots, disabled branches, consumption,
  outstanding receipts and cancellations, legacy and changed units, guarded
  purchase and receipt replay. Concurrent relabel and purchase are tested
  against PostgreSQL.
- HTTP qualification covers authorized, unrelated and unauthenticated reads.
  Postman checks response shape and scope.
- Browser qualification covers retry, changed evidence, shared-offer switching,
  reviewed confirmation and stale unit-period rejection.
- Android and iOS Merchant Hermes exports passed. Interactive native
  acceptance remains unverified on the locked device. Web visual inspection
  used the 400 × 844 Arabic viewport and existing semantic components.
- The 100x bounded calculation check caught 32 of 32 sampled runtime mutations.
  Type-only union declarations were excluded from that runtime mutation scope.
- Live and fast checks and Merchant Web build passed.

See the owning issue for measured qualification times and final results.

PostgreSQL qualification passed 515 checks in 397 seconds, including migrations
227–230 and concurrent relabel. Focused Chrome/HTTP qualification passed 105
checks in 67 seconds, including keyboard navigation and shared-offer reset.
The purchase panel passed the scoped axe WCAG 2.2 AA checks with no violations.
Postman passed 3 cases and 7 assertions. Live and fast checks passed in
18 seconds together on the final cached run. The Merchant Web build passed
in 14.3 seconds. Android and iOS exports passed in 36 seconds together.
The measured first Spec Kit initialization to focused browser completion
window was approximately 42 minutes, including reviews and verification.

The UI/UX Pro Max inventory form guidance informed visible labels and
submission feedback. Brand and design-system guidance retained the existing
semantic components and Arabic typography. Expo UI and native UI guidance
favored the existing shared form controls. Impeccable review inspected the
rendered viewport and corrected the consumption terminology and visible
labels. The local Impeccable detector returned no findings.
