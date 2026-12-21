# Analysis 222: Operator Parcel Exception Visibility and Resolution

## Consistency Checks
- **Schema invariant (`parcel_exception_recorded`)**: Moving `exception` → `returned` keeps `exception_count >= 1`, `exception_reason IS NOT NULL`, `exception_at IS NOT NULL`. Moving `exception` → `cancelled` also preserves those audit columns (`(exception_count = 0) = (exception_reason IS NULL)` and `= (exception_at IS NULL)` still hold).
- **Customer history (`00198`)**: `logistics.customer_parcel_history` already places `delivered`, `returned`, and `cancelled` in terminal history (`items`) and keeps `exception` in `active`.
- **Quoting isolation**: `operator_update_parcel` remains restricted to `status IN ('requested', 'quoted')` and `captain_person_id IS NULL`. No risk of re-quoting an in-custody parcel.
- **Security**: `SECURITY DEFINER` function with `search_path = pg_catalog`, `REVOKE ALL FROM PUBLIC`, `GRANT EXECUTE TO scope_runtime`; HTTP handler enforces `requireOperator(w, r)` before DB execution.
- **AI independence**: Pure deterministic workflow; works identically with AI disabled.
- **Remaining non-blocking gaps**: Native Android/iOS runtime verification, Operator-level parcel financial refund/fee policy (`#23`), parcel documents/manifest, and independent map pins.
