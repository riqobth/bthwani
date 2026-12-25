# Tasks

- [x] Reproduce the clean qualification failure at migration 224.
- [x] Share isolated SQL staging and include the generator in clean snapshots.
- [x] Add focused staging, failure and snapshot regression tests.
- [x] Verify generated-output parity using the qualified sqlc.
- [x] Run the complete clean qualification against a stable candidate.

The isolated qualified sqlc run produced 51 byte-identical outputs in 7.5 s.
The canonical migration was unchanged. Focused Python tests passed for schema
staging, live generation reuse and source snapshot selection.

An exact disposable checkout of `b439dbe1` ran `./dev` successfully in
201.02 s, including 616 integrated runtime checks. Generated outputs and locks
matched the snapshot. The original checkout remained unchanged and owned
resources were cleaned up. Issue #2 records the result.
