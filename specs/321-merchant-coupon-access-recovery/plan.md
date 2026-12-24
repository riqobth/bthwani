# Implementation plan

1. Use the existing Promotions HTTP operations and Store-grant owner.
2. Bind coupon presentation and asynchronous work to the active account,
   Store and section. Clear prior results on refresh or failed read.
3. Route create, state and schedule commands through authorized readback.
   Preserve revision checks and show uncertainty when a result cannot be read.
4. Extend the existing Commerce Admin browser journey with delayed responses,
   actual grant revocation and restoration, and lost command responses.
5. Verify Merchant types and Web, then run the focused isolated browser journey.
