# Implementation plan

1. **Database (`00331_city_platform_hours.sql`)**:
   - Add `geography.city_operating_hours` (`city_id`, `schedule_enabled`,
     `weekly_hours`, `revision`, `updated_at`, `updated_by_subject`).
   - Add `geography.city_platform_open(target_city_id, instant)` evaluating
     `Asia/Aden` local time and overnight spans identically to
     `merchants.store_schedule_open`.
   - Add `merchants.store_availability.outside_platform_hours_policy`
     (`'delivery_only' | 'all_orders'`, default `'delivery_only'`).
   - Add `geography.set_city_operating_hours(...)` with optimistic revision
     check and least-privilege grants.
2. **API / OpenAPI / api-client**:
   - Regenerate sqlc queries for `geography` and `merchants`.
   - Expose public read (`GET /v1/geography/cities/hours` or inside active
     service areas) and Operator write (`PUT /v1/operator/cities/{id}/hours`).
   - Include `outsidePlatformHoursPolicy` on store availability read/write.
3. **Enforcement**:
   - Gate new order checkout/eligibility in SQL/Go by evaluating
     `geography.city_platform_open(city_id, now())` together with each store's
     `outside_platform_hours_policy`.
4. **Applications**:
   - **Operator** (`ServiceAreaPanel.tsx`): configure weekly hours and toggle
     per city with optimistic revision conflict handling.
   - **Merchant** (`AvailabilityPanel.tsx`): choose `delivery_only` vs
     `all_orders` for outside city platform hours.
   - **Customer** (`MarketplaceResults.tsx`): display real city platform hours
     and `مفتوح` / `مغلق` pill in the strip below the header when configured.
5. **Verification**:
   - Verify SQL migration apply/rollback, overnight boundary cases, policy
     enforcement (`delivery_only` vs `all_orders`), Go tests, `check:live`, and
     affected web journeys.
6. **Canonical binding**:
   - Migration 338 adds an explicit Store city selection and guards order
     insertion after replay lookup. No city is inferred from address text.
   - Extend the existing availability revision and authorized update with
     the city and policy. Use the public city-hours directory in Merchant.
   - Read Operator city hours through the permitted public projection.
     Qualify ownership, stale writes, closed/open methods and order replay.
