# Verification

The design review required locking the Store owner's authorization, preserving
immutable request IDs, fencing close against the expected cursor and recovering
old tab checkpoints with their original offer IDs. Migration 223 implements
those rules through the existing catalogue offer owner. The job cursor and
offer write commit together. Rejected rows retain their rejection and remain at
the cursor. A partial close requires explicit confirmation and fences late steps.

The focused PostgreSQL fixture passed authorization, duplicate commands,
creation replay, stale cursor, rejection and close checks. A separate concurrent
PostgreSQL test passed two checks, with competing steps returning one committed
offer and cursor. Full isolated migration qualification passed 493 checks in
about 330 seconds, before the two additional concurrency checks were added to
its harness and verified separately.

Chrome/HTTP passed 15 checks, including recovery in a new browser context
after a committed response was lost. Postman passed six cases and 24 assertions.
Merchant, Operator and Customer Web builds passed. The focused client suite and
live checks passed. Fast checks passed after isolating the synthetic preflight
test's port probes from the active local preview. Production port checks remain
unchanged. Native file selection remains unverified.

The complete import still needs reviewed updates of existing offers, Excel
workbooks and category suggestions. The existing editor and Inventory count
owners remain available for changes to existing and tracked stock.

Independent implementation review found that local storage failure could
block an otherwise recoverable server job. Server controls now remain
available without local storage, and legacy cleanup failures cannot invalidate
server readback. A new browser context with import storage deliberately
unavailable completed the job successfully.
