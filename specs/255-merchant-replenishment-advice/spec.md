# Merchant replenishment advice

## Journey

An authorized Merchant opens stock details for a Store offer and requests a
read-only estimate. The estimate uses the shared stock identity, counting
each location and purchase once even when offers share that stock. It shows
saleable availability, observed consumption and outstanding purchases.
Disabled branches and expired lots are excluded from availability. Historical
consumption includes all locations, including subsequently disabled branches.

Purchase orders have no promised arrival dates. The Merchant explicitly enters
the quantity expected within the planning period, including zero. The entry
must not exceed verified outstanding quantity. Receipts and cancellations reduce
outstanding quantity. Rejected deliveries remain outstanding until received
or cancelled. Orders from a different or earlier unit period are excluded
and their count is shown for manual reconciliation.

The Merchant enters lead days from 0 to 365 and coverage days from 1 to 365.
The estimate is ceil(consumed × (lead days + coverage days) / observed days).
The suggestion is max(0, estimate − saleable available − expected incoming).
Only quantities within the existing purchase limit may prefill the form.

A positive suggestion can prefill the existing purchase form. Before prefill,
read the evidence again and compare Store, offer, stock, unit, unit epoch,
history days, available, consumed, incoming and unverified order count. Any
change requires another explicit incoming entry and review. The Merchant
selects a supplier, reviews the quantity and confirms through the existing
purchase workflow. Advice never writes stock or creates a purchase.

## Observation period

Observed days are complete rolling 24-hour periods ending at database
statement time, capped at 28. History begins at the stock opening or latest
unit recount, whichever is later. Consumption means inventory movements of
kind consume with native origin after the unit-period boundary. Legacy
snapshots, reservations, transfers and counts do not contribute. Fewer than
28 days is disclosed. Zero complete days withholds the estimate. Zero recorded
consumption is shown without inventing demand.

## Alternatives

Assuming every open purchase will arrive reduces input but can understate
need when deliveries are late. Explicit expected quantity is safer without
promised dates. Server-side calculation would centralize the formula but
would require another request for every input edit. The Merchant calculates
the bounded, read-only suggestion with exact integers and rechecks evidence
before prefilling the authoritative purchase workflow.

## Risks and mitigations

The Inventory read resolves the authorized Store and offer to its stock pool
and uses one statement snapshot. Purchase permission is required. The purchase
workflow rechecks authorization and retains its existing confirmation and
recovery. Unit changes capture a movement identity on purchases under the
stock lock, so A to B to A cannot revive an older order. Existing orders with
a prior unit change remain unverified.

SQL aggregates use numeric quantities and return bounded decimal strings.
The client uses integer arithmetic and withholds prefill above the purchase
limit. Stock and time indexes support the evidence query. Large histories can
still increase read cost, so no per-offer fanout or truncated page totals are
used. The estimate is a rate based on recorded consumption and can be
unreliable with limited history or changing demand.

Confirmation carries the reviewed stock identity and unit epoch into the
purchase transaction. A changed epoch rejects a new order even when the unit
name has reverted. A retry of the original committed request returns its
original receipt. New receipts against orders from a prior epoch are rejected.
Previously linked receipts remain replayable and the remaining order may be
cancelled for manual reconciliation. Changing offers resets the form even
when both offers share stock.
