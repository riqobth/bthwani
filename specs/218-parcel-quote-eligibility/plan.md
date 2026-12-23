# Plan

1. Add forward migration `00196_parcel_quote_eligibility.sql` replacing `logistics.operator_update_parcel` to call `geography.require_active_service_areas(existing.pickup_area_id, existing.dropoff_area_id)` when `next_status = 'quoted'`, mapping `invalid_parameter_value` to `ERRCODE = '40001'` (`409` at the HTTP handler).
2. Keep `next_status = 'cancelled'` allowed regardless of service-area status.
3. Update `apps/operator/src/features/logistics/LogisticsPanel.tsx` so a `409` conflict during quoting reports that the parcel changed or a service area is no longer available and refreshes the list.
4. Extend `backend/database/tests/parcel_service_eligibility.sql` and `tools/locked-migrate/verify.py` to verify inactive area/city quote rejection, cancellation recovery, and reactivation.
