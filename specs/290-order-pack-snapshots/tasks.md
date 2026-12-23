# Tasks

- [x] Capture new typed pack measurements and expose scoped readback.
- [x] Preserve legacy HTTP representation and validate the opt-in contract.
- [x] Display measured totals in Customer, Merchant and Operator order items.
- [x] Complete locked migration verification and record integrated evidence.

## Evidence

Live and fast checks passed, as did all four Web builds in 27.5 s.
Shared Catalogue Chrome qualification passed 11 checks in approximately 53 s,
including scoped readback for all three roles and legacy response compatibility.
Locked PostgreSQL qualification passed 564 checks in approximately 370 s.
The first run exposed an obsolete publication decision in the SQL fixture.
The corrected fixture passed independently and in the full run. Owned test
containers and volumes were removed. Biome staged lint passed with existing
warnings and informational diagnostics. Native acceptance remains unverified.
