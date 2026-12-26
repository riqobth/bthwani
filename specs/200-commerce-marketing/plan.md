# Plan

Promotions owns campaign records and scheduling, Store authorization and platform featuring. Reuse coupon ownership and checkout rules. Content and finance remain separate. Use revision checks for updates and re-read after uncertain writes. Public reads require a published Store, eligible coupon and an active campaign. Report only scoped aggregate order data. Reuse existing navigation and UI components.

Retain the selected coupon through an unconfirmed create and reconcile it
with the authorized campaign list on the next successful read. The database
permits one campaign per coupon. Do not automatically repeat the write.

Use the existing Operator list readback after uncertain featuring writes.
Keep read failures visible and distinguish an observed state from confirmation
of the original write.

Use the existing public Store and scoped catalogue lookup. Set
EXPO_PUBLIC_CUSTOMER_ORIGIN to the Customer HTTPS origin for Merchant and
native Customer builds. Customer Web uses its own origin. Reuse the Captain
QR renderer from ui-expo and system sharing with a Web copy fallback.

Reuse public campaign eligibility and Finance journal evidence via aggregate
SQL. Extend the existing OpenAPI responses, clients and existing screens.
Qualify with transactional coupon/refund fixtures and synthetic Web journeys.

Reuse the existing checkout attempt for optional Customer-selected campaign
context. Extend aggregate reports from orders and Finance postings. Keep
unlinked orders and older clients usable. Verify cross-Store isolation,
replay, withdrawal, currency separation and refund accounting.
