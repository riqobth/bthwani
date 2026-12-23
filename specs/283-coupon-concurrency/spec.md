# Coupon redemption and cancellation concurrency

Two orders competing for the last coupon use cannot both redeem it.
Cancellation restores that use once, while retaining captured discount
terms and the historical order total. A later eligible order may redeem it.
The verification uses synthetic merchant-funded coupons in disposable PostgreSQL.
