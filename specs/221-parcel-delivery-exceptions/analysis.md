# Analysis

- **Reference:** Fleetbase courier order exception/return states (adapted to BTHWANI's PostgreSQL-owned custody revision model).
- **Custody invariant:** `handoff_code` is strictly `NULL` outside `in_transit`, enforced by existing trigger `rotate_parcel_handoff` and constraint `parcel_handoff_in_custody`.
- **Idempotency & Concurrency:** Every exception, retry, and return transition requires `FOR UPDATE` + `expected_revision` matching `revision` (`40001` → HTTP `409`).
- **History boundary:** `exception` stays in Customer active parcels and Captain active work; `returned` moves to Customer history alongside `delivered` and `cancelled`.
- **Backward compatibility:** Existing `accept`, `pickup`, `deliver` (blocked), quote approval, and service eligibility rules (`00194`–`00196`) are preserved verbatim.
