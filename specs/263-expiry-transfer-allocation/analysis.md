# Allocation review

The shared lot allocator previously sorted expired lots ahead of eligible
lots for transfers and dispatches. The forward migration orders eligible lots
first, then by expiry and ID. Untracked saleable quantities precede expired lots. It retains expired physical transfers, unchanged
lot identity, existing untracked quantities and the single Inventory writer.
Reservations still exclude expired lots. No historical data is rewritten.

Fleetbase Pallet at `d1b07c89564fca3616e258a9166c5d008cf1a851`,
`server/src/Models/StockTransfer.php`, supplied transfer context in #24 and
spec 243. Its model does not establish BTHWANI lot allocation semantics.
The existing allocator is the correct owner. No upstream code is imported.

The regression fixture failed on the original allocator. It covers direct
transfer, expiry at the destination, return, dispatch and receipt, and
rejection of an expired branch reservation. A second failing regression covered untracked saleable quantities before expired lots. Four manually seeded SQL
mutations were caught in isolated PostgreSQL, including reversed expiry
ordering and permitting expired reservations.

The focused Merchant HTTP/Chrome transfer journey passed 43 checks,
including lost-response recovery and authorization. The bundled Chromium
could not start with sandboxing on this host. The supported Chrome channel
passed with sandboxing enabled. No native device acceptance is claimed.

Live and fast checks passed. The locked migration qualification passed 535 checks in approximately
370 seconds, including upgrade and interruption recovery. External CodeRabbit disclosure was not authorized. The change
uses the existing contracts and screens, with no new design or public API.
Graphify and a fresh architectural review were unnecessary for this
directly traceable ordering correction.
