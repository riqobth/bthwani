# Consistency and risks

A campaign references a coupon in the same Store. Pausing a campaign removes its placement and leaves existing coupon commitments intact. Featuring requires current merchant consent. Results count all completed orders using the coupon, including direct code entry, and do not claim causal attribution. No customer lists, paid messages or platform-funded discounts are introduced. Review tenant isolation, concurrent consent changes, expired coupons and uncertain writes. Independent Goldfish review is unavailable under the current delegation constraint.

The implementation uses a unique coupon per campaign and shares the revision between Store and Operator changes. A stale Store update reloads the current state after a conflict. Platform featuring requires explicit Store consent and is removed when consent is withdrawn. Public reads also check the coupon and Store publication state.

Direct engineering review covered ownership, privacy, concurrency and unknown writes. Independent Goldfish review was unavailable under the delegation constraint. PostgreSQL migration qualification passed 350 checks, including the new campaign fixture. Go promotion and API composition tests, the OpenAPI validator, three application type checks and 206 client checks passed. The live Chrome journey verified creation, Operator featuring, customer discovery, stale revision recovery and pausing. Native device verification was unavailable. Platform-funded campaigns and marketing messages remain outside this increment.

Fleetbase Storefront e7e6c706c73a (server/src/Promotions/PromotionEngine.php)
keeps eligibility at checkout. Sharing needs no new promotion writer.
Shopify Dawn snippets/share-button.liquid informed the copy fallback only.
No tracking, payout, customer list or external redirect service is required.

Funding review: keep Store funding only. No approved platform budget,
allocation, reversal terms or spend authority exist for this increment.
A later decision must specify currency, capped reservations, expiry, retries,
refund allocation and stop authority before activation. No new ledger.
Use current public eligibility for suggestions only. Checkout and discovery
revalidate independently. Aggregate refunds per order before summing sales.

Guidance uses the existing Store stock priorities snapshot for the chosen
period. Show one tip in order of stock risk, cancellations plus rejections
exceeding completions, then an item seen in completed orders. This is a
review heuristic, independent of coupon performance. No tip without evidence.
Operator opportunities use published Store eligibility and current campaign
consent. A refund prompts review without claiming a cause. Calculations of
remaining fixed coupon exposure use integer minor units and include direct use.
A usage limit alone cannot cap percentage discounts in currency.

Reused the deterministic guidance direction in the intelligence reference
0fae2b0300eb9985a23e04b254f9110962b75fb9, section 1. Direct design review
covered expired schedules, cross-Store reads, stale results and double
counting. No independent Goldfish or hosted CodeRabbit review was performed.
Use the existing OpenAPI, real PostgreSQL and browser tests for these reads.

Verification of campaign evidence at 4c3e3a7b: check:live passed 8
affected checks and check:fast passed 11. The isolated PostgreSQL migration
qualification passed 668 checks, including coupon refund and concurrency
fixtures. The campaign eligibility SQL fixture and the full coupon refund
fixture also passed against the current synthetic schema. Go promotion and
HTTP transport tests passed.

Synthetic Chrome passed marketing/live-browser.cjs and share-browser.cjs.
The report and stock failure cases in the browser used intercepted responses.
The SQL fixture separately verified actual settled and refunded amounts.
Native sharing, physical QR scanning and production origin configuration
remain unverified. Platform funding remains disabled pending an owner
decision on budget and financial policy. No link attribution or incremental
sales measurement is claimed.
