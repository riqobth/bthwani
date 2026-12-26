# Tasks

- [x] Record owner decisions (per-city hours, per-store enforcement policy).
- [x] Add `backend/database/migrations/00331_city_platform_hours.sql`.
- [x] Update `infra/dev/migrations.sha256` and verify migration up/down + 8/8 `city_platform_open` boundary & overnight tests on live PostgreSQL (`stores`).
- [ ] Wire sqlc queries, OpenAPI contract, generated api-client, and Go handlers.
- [ ] Enforce `outside_platform_hours_policy` at checkout/order creation for delivery vs pickup.
- [ ] Add Operator city-hours editor (`ServiceAreaPanel.tsx`).
- [ ] Add Merchant outside-hours policy toggle (`AvailabilityPanel.tsx`).
- [ ] Show real city operating hours and open/closed pill in Customer (`MarketplaceResults.tsx`).
- [ ] Run Go, SQL, and `pnpm run check:live` / journey verification.
