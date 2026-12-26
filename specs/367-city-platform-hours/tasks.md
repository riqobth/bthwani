# Tasks

- [x] Record owner decisions (per-city hours, per-store enforcement policy).
- [x] Add `backend/database/migrations/00331_city_platform_hours.sql`.
- [x] Update `infra/dev/migrations.sha256` and verify migration up/down + 8/8 `city_platform_open` boundary & overnight tests on live PostgreSQL (`stores`).
- [x] Wire sqlc queries, OpenAPI contract (`GET /public/city-hours`, `PUT /operator/cities/{cityId}/hours`), generated api-client, and Go handlers (`city_hours.go`).
- [x] Add authoritative policy helper `geography.store_allowed_for_city_hours` (`00332_city_hours_policy_enforcement.sql`) + `scope_runtime` grants and verify 8/8 matrix test on live PostgreSQL. (Wiring into `checkout` RPC and `AvailabilityPanel.tsx` selector remains next.)
- [x] Add Operator city-hours editor (`ServiceAreaPanel.tsx`).
- [ ] Add Merchant outside-hours policy toggle (`AvailabilityPanel.tsx`).
- [x] Show real city operating hours and open/closed pill in Customer (`MarketplaceResults.tsx`).
- [x] Run Go build/tests (`geography`, `httpapi`) and `pnpm run check:live` (`PASS 6 affected checks`).
