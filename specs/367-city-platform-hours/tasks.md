# Tasks

- [x] Record owner decisions (per-city hours, per-store enforcement policy).
- [x] Add `backend/database/migrations/00331_city_platform_hours.sql`.
- [x] Update `infra/dev/migrations.sha256` and verify migration up/down + 8/8 `city_platform_open` boundary & overnight tests on live PostgreSQL (`stores`).
- [x] Wire sqlc queries, OpenAPI contract (`GET /public/city-hours`, `PUT /operator/cities/{cityId}/hours`), generated api-client, and Go handlers (`city_hours.go`).
- [x] Add authoritative policy helper `geography.store_allowed_for_city_hours` (`00332_city_hours_policy_enforcement.sql`) + `scope_runtime` grants and verify 8/8 matrix test on live PostgreSQL. (Wiring into `checkout` RPC and `AvailabilityPanel.tsx` selector remains next.)
- [x] Add Operator city-hours editor (`ServiceAreaPanel.tsx`).
- [x] Add explicit Merchant city selection and outside-hours policy control.
- [x] Enforce the selected city's hours for new orders while preserving replay.
- [x] Add isolated SQL policy and authorization checks.
- [x] Verify Merchant Web selection, Operator update, checkout and receipt
  replay for pickup and delivery in the isolated city-hours journey
  (23 checks, cleanup verified).
- [x] Activate migration 338 in the local development profile and verify
  all eight runtime health checks. `check:fast` passed 12 affected checks.
- [x] Show real city operating hours and open/closed pill in Customer (`MarketplaceResults.tsx`).
- [x] Limit the strip to the selected city, use the Asia/Aden calendar for overnight hours, and refresh the current status.
- [x] Run Go build/tests (`geography`, `httpapi`) and `pnpm run check:live` (`PASS 6 affected checks`).

The city-hours day calculation passed focused tests. A rendered Customer
fixture showed no unselected city and displayed the selected city's hours.
Migration 338 binds the Store explicitly to a canonical city. An unbound
Store is blocked for new orders when any city schedule is enabled.
