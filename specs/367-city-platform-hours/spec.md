# Per-city platform operating hours

## Owner decisions (2026-12-26)

1. **Per-city schedule**: Each city in `geography.cities` has its own separate
   platform operating hours (`Asia/Aden` local time).
2. **Per-store enforcement policy**: Each store configures whether being outside
   its city's platform operating hours pauses:
   - `delivery_only` (default): pauses delivery only; pickup remains available
     when the store itself is open and supports pickup.
   - `all_orders`: pauses both delivery and pickup new orders.

## Invariants

- Reuse `merchants.valid_weekly_hours(jsonb)` so city schedules share the exact
  canonical 7-day, non-overlapping, overnight-capable `Asia/Aden` format.
- Cities without a configured row or with `schedule_enabled = false` remain
  open by default.
- Already accepted orders, fulfillment, and idempotent retries are unaffected.
- Customer home strips display real city status/hours only when backed by the
  persisted city configuration; never fabricate hours.
