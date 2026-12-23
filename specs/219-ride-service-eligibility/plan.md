# Plan

1. Add forward migration `00197_ride_service_eligibility.sql` replacing `mobility.captain_list_rides` and `mobility.captain_transition_ride` to preserve vehicle safety-hold, availability, privacy, and custody invariants while adding active service-area and city checks for unassigned offers and `accept`.
2. Add `backend/database/tests/ride_service_eligibility.sql` and wire it into `tools/locked-migrate/verify.py`.
3. Verify with `tools/locked-migrate/verify.py`, `verify_dev.py --mobility-logistics-only`, and `pnpm run check:live`.
