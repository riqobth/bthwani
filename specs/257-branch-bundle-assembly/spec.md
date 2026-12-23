# Assemble bundles at a branch

A Store owner selects a central location or an enabled Store branch when
recording prepacked bundle assembly. Consume the recipe's components at that
location only and add the output to the same location. Shared component stock
is aggregated before checking availability. Never borrow central stock for a
branch assembly.

For tracked assembly, require dated, eligible component lots and a new output
lot code. The output inherits the earliest component expiry. Untracked assembly
uses only untracked quantities. Preserve existing central commands and receipts.
A retry must match the original location and intent.

Inventory owns all movements and the receipt. Lock root stocks in identity order,
then branch stocks in root identity order, and validate the branch under a
shared lock. Create a missing output location only after validation. Failed
commands leave all quantities and receipts unchanged. Existing orders and
reservations remain untouched.

The Merchant selects an authorized branch from existing Store branches and
reviews the location and quantities before confirmation. Recovery retains the
original location. A disabled branch cannot receive a new assembly.

Fleetbase Pallet StockTransfer at d1b07c89564fca3616e258a9166c5d008cf1a851,
server/src/Models/StockTransfer.php, informs location ownership. BTHWANI's
existing assembly and stock functions remain the implementation owners.

## Alternatives and limits

Keeping assembly central requires a transfer in both directions and changes
physical location records for work that occurs at a branch. A separate branch
writer would duplicate recipe, lot and replay rules. Extend the current command
with an optional branch identity instead. Central requests retain their shape.

Branch stock rows are children of the root stock. Movement and lot balances
use the physical child ID. Lot identity remains attached to the root, including
lots previously transferred to the branch. New output lots belong to the root
and their balances belong to the selected child. Missing input locations fail.
A missing output location is created only after validation under the root lock.

The receipt carries the branch only for branch commands. Existing receipts
remain readable, and the request identity is shared across both locations.
No historical data is rewritten. A failed transaction rolls back newly created
locations, movements and lots. Recovery proceeds forward with the original
request. Branch selection does not reserve stock or guarantee availability.
