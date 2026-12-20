# Analysis

Creation and activation already exist. Correcting a date currently requires creating a different code. Existing orders retain their redemption evidence. Check the historical redemption table, including released redemptions, while holding the same coupon lock used by redemption. A concurrent redemption and schedule correction must serialize. No discount or funding terms change.

Verification passed 344 migration checks through v168, including the scoped schedule and historical redemption fixture. The Merchant browser journey passed 35 checks, including one write and recovery after a lost response. Local source checks and the HTTP contract validator passed. The fixture checks revision conflicts sequentially; the shared row lock provides serialization with redemption.
