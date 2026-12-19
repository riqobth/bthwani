# Spec 145 — Order Coupon Redemption

**Status:** Draft (Cycle 6)
**Issues:** #52 (Commerce checkout/orders), #58 (Content & promotions)

## Goal
Connect merchant-funded coupons (`promotions.coupons`) directly to order placement (`POST /orders`) so customers receive the actual discounted order total inside the same atomic transaction, with strict idempotency, row-locked redemption counting, and transparent receipt readback.

## Invariants
1. **Single Owner & Atomic Transaction:** Coupon redemption state lives in `promotions.order_redemptions` (owned by `promotions`, revoked from `scope_runtime`). Validation, `redeemed_count` increment, redemption record insertion, and `commerce.orders.total_minor` reduction execute inside the same database transaction as `commerce.create_order_with_coupon`.
2. **Concurrency & Redemption Cap:** `promotions.redeem_order_coupon` locks the matching `promotions.coupons` row `FOR UPDATE` before checking `max_redemptions`, preventing over-redemption under concurrent checkouts.
3. **Strict Idempotency:** Retrying the same `requestId` with a different `couponCode` (or adding/removing one) returns `409`. `matchesOffers` verifies `appliedCoupon.code` matches `input.couponCode`.
4. **Backward Compatibility:** `couponCode` on `CreateOrderInput` and `appliedCoupon` on `Order` are optional. Existing orders and callers without coupons behave identically.
5. **Finance Compatibility:** `finance.order_hold`, `order_release`, and `order_settle` continue reading `commerce.orders.total_minor`, which now holds the net discounted amount for merchant-funded coupons.

## Changes
- Migration `backend/database/migrations/00117_order_coupon_redemption.sql` (+ checksum in `infra/dev/migrations.sha256` + `v117` probe in `tools/locked-migrate/verify.py`)
- Contract `backend/contracts/http/openapi.json` (`AppliedOrderCoupon`, optional `couponCode` on `CreateOrderInput`, optional `appliedCoupon` on `Order`) + codegen (`sqlc`, `oapi-codegen`, `openapi-typescript`)
- Backend `backend/internal/modules/commerce/{internal/queries/query.sql,order_inputs.go,order_commands.go,order_projection.go,orders.go}` + tests
- API Client `packages/api-client/src/contracts.ts` & `operations/commerce.ts` + tests
- Customer UI `apps/customer/src/features/checkout/{CouponPreview.tsx,CartReview.tsx}`
