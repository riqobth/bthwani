# Assemble bundles from recorded lots

Extend central prepacked assembly (#24, owner decision 37) to components with
recorded lot quantities and expiry dates. The Store owner supplies a new output
lot code. Inventory selects eligible component lots by expiry and records their
quantities and identities in the assembly receipt. The output lot expires on
the earliest component expiry. Existing untracked assembly remains available.

Require fully tracked, dated inputs for this mode. Reject shortages, expired
lots, reused output codes, shared input/output stock and branch stock. Commit
the stock movements, output lot and receipt atomically. Retries use the same
request and code. A changed request conflicts with either assembly mode.

Fleetbase Pallet `d1b07c89564fca3616e258a9166c5d008cf1a851`,
`server/src/Models/StockTransfer.php` provides location movement context.
BTHWANI's v170 lot allocation and v188 assembly are the owners for this
operation. No reference code is imported. Branch and mixed provenance remain
outside this increment.
