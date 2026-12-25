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

The next increment records a Customer's explicit link selection in the
existing reviewed checkout. An order can use a coupon without selecting a
link, or select a link without using the coupon. Reports keep these counts
separate. A link is self-reported context and does not establish a visit or
incremental sales. Return counts use distinct Customers with an earlier
completed order at the same Store. The Operator sees net posted platform
revenue for the coupon cohort, including recorded refund reversals. Store
responses redact platform revenue. Unsettled counts are derived from the
completed and matched settlement counts.

The implementation reuses the existing Store link and QR, checkout attempt,
coupon redemption and Finance journal authorities. Direct review covered
legacy-client replay, ownership, foreign campaign IDs, currency, refund
reversal and uncertain writes. No new financial writer or external tracking
service is used. The full isolated migration qualification passed 669 checks.
Chrome and the real API passed 38 focused checks, including a settled
link-only order and report readback after closing its attempt. The live and
fast checks passed 9 and 11 affected checks. Expo Web exports and SDK package
checks passed for all three apps. Native device verification remains open.
Independent Goldfish review and hosted CodeRabbit review were unavailable
under the current authorization. The focused review used direct source,
PostgreSQL, Go, client and browser evidence.
The 100x sampled report check caught 29 of 30 planted changes in the selected
validation lines. One combined timestamp guard change survived. The separate
public campaign test covers public terms and pagination, with 4 of 12 sampled
changes caught across the wider module. These samples do not establish complete
mutation coverage.
