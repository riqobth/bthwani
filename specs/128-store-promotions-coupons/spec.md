# Store promotions and coupons foundation (#58)

## Scope
First authoritative vertical slice of the `promotions` domain (`#58`), strictly merchant-funded (`funding_source = 'merchant'`) with no invented platform or shared funding terms and no unapproved stacking:
- **PostgreSQL (`00108_promotions_coupons.sql`)**:
  - Dedicated `promotions` schema with `promotions.coupons` table (no direct table privileges granted to `scope_runtime`).
  - Owner-checked `SECURITY DEFINER` functions:
    - `promotions.list_store_coupons(subject, target_store)`
    - `promotions.create_store_coupon(...)`
    - `promotions.set_store_coupon_active(subject, target_store, coupon_id, expected_revision, next_active)` (optimistic revision locking)
    - `promotions.validate_store_coupon(target_store, coupon_code, subtotal_minor, order_currency)` (public read-only preview; no mutation or stacking)
    - `promotions.operator_list_coupons()` (read-only Operator oversight)
- **Go Module (`backend/internal/modules/promotions/`)**:
  - `GET /stores/{id}/coupons`
  - `POST /stores/{id}/coupons`
  - `POST /stores/{id}/coupons/{couponId}/state`
  - `POST /public/stores/{id}/coupons/validate`
  - `GET /operator/promotions/coupons`
- **`@bthwani/api-client`**: typed operations and strict runtime validation.
- **Merchant UI (`apps/merchant`)**: `العروض والكوبونات` workspace section (`CouponsPanel.tsx`) to list, create, activate, and pause Store coupons.
- **Operator UI (`apps/operator`)**: `#/promotions` (`العروض والكوبونات`) read-only oversight table (`PromotionsPanel.tsx`).

## Acceptance
- SQL fixture `backend/database/tests/promotions_coupons.sql` passes, including auth isolation, duplicate code rejection, optimistic revision conflict, expiry/cap checks, percentage/fixed math, and zero raw table access.
- `python3 -B tools/locked-migrate/verify.py` passes through `v108`.
- Go unit tests in `./internal/modules/promotions/...` pass (`401`/`403`/`400`).
- `@bthwani/api-client` tests cover all 5 operations and invalid payload rejection.
- `pnpm run check:fast` and `pnpm --filter @bthwani/operator run build:web` pass.
- Focused Playwright checks verify Operator `#/promotions` and Merchant workspace navigation cleanly.
