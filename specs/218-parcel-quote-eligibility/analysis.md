# Analysis

Root cause: `00165_parcel_quote_expiry.sql` replaced `logistics.operator_update_parcel` without checking `geography.require_active_service_areas`. Later migrations `00194` (Customer approval and Captain acceptance) and `00195` (Captain offer list) enforced active service areas and cities, leaving Operator quoting able to create un-approvable quotes for deactivated areas or cities.

No HTTP contract or sqlc signature changes are required: `operator_update_parcel` already returns `40001`, which `backend/internal/modules/logistics/parcels.go` maps to HTTP `409`. `operator_update_parcel_expiry` delegates to `operator_update_parcel` before updating `quote_expires_at`, so both paths are protected consistently.

Reference decision: aligns with Fleetbase's single-owner service-zone eligibility validation before quote commitment while preserving cancellation recovery and existing custody.
