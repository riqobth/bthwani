# Tasks

- [x] Add forward migration `00197_ride_service_eligibility.sql`.
- [x] Add PostgreSQL fixture `backend/database/tests/ride_service_eligibility.sql` and wire into `tools/locked-migrate/verify.py`.
- [x] Run isolated locked-migrate verifier and record results.
- [x] Run `check:live` and affected mobility/logistics journey check, commit checkpoint, and update issue #56.

Verification (2026-12-22):
- `tools/locked-migrate/verify.py`: 402 checks passed (including v197 inactive area/city offer filtering, accept rejection, reactivation, and assigned custody completion through `arrive`, `start`, `complete`).
- `verify_dev.py --mobility-logistics-only` (Chrome): 73 checks passed (HTTP + browser across Customer, Operator, Captain).
- `pnpm run check:live`: passed (~2.7s).
- Not verified here: native Android/iOS runtime (unaffected DB-only change). No push performed.
