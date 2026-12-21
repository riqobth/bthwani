# Tasks

- [x] Add forward migration `00196_parcel_quote_eligibility.sql`.
- [x] Clarify Operator conflict message when quoting fails with 409.
- [x] Run isolated locked-migrate verifier and record results.
- [x] Run `check:live` and affected checks, then commit checkpoint and update issue #57.

Verification (2026-12-22):
- `tools/locked-migrate/verify.py`: 400 checks passed (including v196 inactive area/city quote rejection, cancellation recovery and reactivation).
- `verify_dev.py --mobility-logistics-only` (Chrome): 73 checks passed (HTTP + browser across Customer, Operator and Captain), including updated 409 conflict message in Operator.
- `pnpm run check:live`: passed (Biome lint, docs, workspace, client/theme tests, Go tests, Nx affected typecheck).
- `pnpm exec nx run operator:build:web`: succeeded (4.9s).
- Not verified here: native Android/iOS runtime checks (not affected by this DB/Operator change). No push performed.
