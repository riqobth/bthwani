# BTHWANI local synthetic data

## Scope

This policy owns the lifecycle of synthetic data in the local development market. Product requirements remain in [PRODUCT](PRODUCT.md), domain ownership in [ARCHITECTURE](ARCHITECTURE.md), engineering acceptance and migration procedures in [DEVELOPMENT](DEVELOPMENT.md), and security obligations in [SECURITY](../SECURITY.md).

## Scenario files

Keep local market scenario SQL in [`infra/dev/demo/`](../infra/dev/demo/). Name each file for its scenario and connect it to the local runner and verification as needed. The runner controls when scenarios execute. Domain operations remain responsible for business rules and authorization. Database migrations remain in `backend/database/migrations/`, and domain test fixtures stay with their owners.

## Daily market

Initialize a small, useful market in the daily local profile. Include published stores, offers, stock and authorized accounts sufficient to exercise the available Customer, Merchant, Captain and Operator journeys. Use configurable synthetic examples and add scenarios as needed. Exact names, prices and counts are development inputs.

Use YER for the daily market's product prices and choose plausible fictional
amounts for the Yemeni market. Store amounts in the currency's minor units.
There is no requirement to vary prices by city. When developing a feature,
correct unrealistic prices in the scenarios touched by that work and keep
related totals and fees consistent. There is no need for a separate cleanup of
all existing prices. Tests may retain small amounts chosen to exercise
arithmetic or boundary cases.

Use the owning domain operations for business changes, including publication, consent, inventory, orders and financial records. Use the local identity and payment providers. Keep orchestration in local development tooling. Applications read persisted data through their authorized contracts and allow normal authorized edits.

Ordinary restarts preserve data, user edits, revoked consent and completed operations. Repeated initialization must not duplicate records or overwrite edits. Detect conflicts and expose partial failures with a safe retry path. The local profile records successful initialization. Later starts leave the market alone, even when the seed source changes. A scoped reset recreates it from the current source. Additional scenarios are explicit and bounded. Automated market activity is optional and must not alter the daily market unexpectedly.

The fresh market publishes a synthetic manager invitation policy with a one-hour
invitation limit and a one-day access limit. An owner creates a private
invitation code for the recipient and can revoke access.
Use `./dev live up all --staff-policy-demo` to initialize the policy in an
existing market without overwriting a later Operator decision. Market replay
preserves subsequent policy versions and staff decisions.

The fresh daily market includes a measured offer and an active seven-day
synthetic campaign in the bakery Store for the newest and discounted collections.
The bakery Store inquiry includes a synthetic product photo and a recorded video reply.
The Customer has one pending in-app basket reminder and one unread delivered
reminder for a bakery offer. The delivered example uses a synthetic clock
adjustment and the normal consent and reconciliation operations. Reminder
history and cancellation remain editable during ordinary use.
The fresh market also publishes explicit Store cancellation choices and
creates one pending unpaid Store Order for Customer cancellation and Merchant
rejection. The order captures that policy. Replay preserves later decisions
and Operator policy edits. The second Store has two published pickup branches
with different stock balances for reviewing a new pickup order. Branch edits
remain intact on replay. The bakery also has a paid, accepted Store Order
with a pending whole-line removal proposal. The Customer can review the
revised total and approve or reject it. Replay preserves that decision and
the corresponding financial and stock records.
The fresh market publishes permission for optional Store delivery thresholds
and configures fictional YER minimum and free-delivery thresholds for the bakery.
Customer checkout displays these thresholds and checks the minimum after discounts.
The order retains the reviewed versions and eligibility. The synthetic delivery
area has an explicit zero base fee. A positive fee blocks new delivery until
funding is integrated. These settings do not
activate delivery fees or identify a funding party.
Market replay preserves later Store settings and platform publications.
The bakery also has a pending synthetic platform-funded threshold-exemption
proposal in Finance. The Store owner can consent and the Operator can activate
its agreement evidence. This does not activate fees or financial postings.
The fresh market configures synthetic platform rules for the neighborhood market and Store rules for the bakery. The
Operator and Merchant can revise or stop their respective rules. Replay
preserves subsequent revisions. These fictional rates do not establish product defaults.
Use `./dev live up all --profile development --loyalty-earning-demo` to complete and settle a synthetic bakery order and read its earned points. The scenario requires the active nonoverlapping Store program, saleable stock, and a Captain available for the synthetic delivery. Replay preserves the completed order and later program edits. A conflicting or stopped program is reported for review.
Reset the owned profile to recreate these initial attachments.
An existing profile retains its edits and campaign dates. An explicit development
profile reset recreates the example.

Use `./dev live up all --profile development --checkout-choice-demo` to
prepare the bakery Store's synthetic pickup agreement for wallet, cash and
mixed payment. Cash is collected by the Store and the wallet share is
released to the Merchant on completion. The Merchant can remit the recorded
commission from the available balance. Existing active agreements are preserved
on replay. A conflicting agreement requires review or an owned profile reset.

## Discovery and reservation category data

Seed a small, representative taxonomy for the daily market. Use clear Arabic
names that describe the business or booking type. The approved local examples
may use «التجريبية» in their names. Organize discovery examples into main
categories and child categories only when the current domain contract supports
that hierarchy.
For example, «مقاضي وبقالة» contains «سوبرماركت»، «محلات الخضروات والفواكه»،
«محلات اللحوم»، «محلات الدواجن»، «محلات الأسماك»، «محلات البهارات» and
«مخابز». «مطاعم»، «مقاهي» and «أجهزة إلكترونية» are other main-category
examples. A main category may have children when useful, such as restaurant
types under «مطاعم».

For reservations, an example is «الإقامة» with children «فنادق»، «شاليهات»،
«شقق فندقية» and «منتجعات». Keep booking discovery separate from shopping
discovery. These examples define the intended synthetic starting data. Operators
manage active names, icons, order and visibility through the owning category
operations.

Associate each example Store with the most specific applicable discovery
category. Browsing a parent should include eligible Stores in its children.
For categories without children, show eligible Stores directly. A Store opens
its own offers, with Product categories such as «فواكه» and «خضروات» available
to organize or filter goods. Customers may also search directly for a product.
For bookings, show eligible places and their bookable offers, with the dates
and terms supplied by the reservation domain. Avoid requiring customers to
visit every level to reach a Store, product or booking.

The synthetic reservation setup seeds «الخدمات التجريبية للحجوزات» with
child categories for stays and photography through the canonical Operator
category operation. The public Customer category contract returns active
reservation categories and their parent IDs. Parent selection includes
eligible offers assigned directly to the parent or its active children.
The public category list also retains active Store categories and distinct
service destinations such as «وصل لي» and global-site shopping. Store-specific
demo logo and cover media belong to the Store media workflow. Keep generated
fixtures under `infra/dev/demo/media/` and initialize them through the existing
Merchant upload and Operator publication operations.
The local synthetic Operator account also receives the sourcing, hub-receipt
and group-assignment capabilities, and the site-publisher role, needed to
exercise assisted shopping. These grants belong only to the disposable local
market and do not define production staff access.

The daily market publishes synthetic assisted-shopping entries for SHEIN,
AliExpress, Amazon and Noon through the site publisher operation. Use HTTPS
product links on the listed domain or its `www` host. These entries provide
local examples for link validation and quote review. They grant no supplier
agreement or permission to make real purchases. Replay preserves Operator
changes, including deactivation and domain edits.

Keep Store discovery, reservation discovery and Product categories distinct.
Assign shopping categories to Stores selling products and booking categories
to Stores offering reservations through their owning operations. A booking-only
Store must not be assigned an unrelated shopping category. A Store may
participate in both journeys when applicable. A product category describes the
goods themselves. Delivery eligibility and service areas remain separate
operational settings.

Use a product-only Store and a booking-only Store as the normal examples for
activity-aware setup and navigation. Prepare a Store with both activities as a
separate optional scenario when verifying combined use. Daily setup should not
require both activities. Use lodging, photography and music examples to check
that the shared workspace works across booking types. Exercise authorized staff
access, new request visibility,
confirmation and cancellation, retries, and access to history after intake
stops. Check overlapping dates and capacity, including shared resources if
multiple offers for one resource are supported. Preserve later Operator and
Merchant edits on replay.

Use fictional Store and offer names for individual examples. Do not create a
new public category for each test, Store or offer. Keep specialized test
categories in isolated test profiles when a test needs them. Category
assignment screens should make the destination clear and avoid presenting
unrelated Stores as candidates for reservation assignment.

When changing these scenarios, update initialization and replay verification
alongside the seed. Check the Customer discovery destinations and the Operator
assignment views with representative Stores and offers. Preserve subsequent
Operator edits and Merchant assignments on replay. Existing profiles retain
their data until an explicit scoped preparation or reset is requested.

## Development alongside product changes

When a feature needs data to exercise its behavior, the implementer owns the
affected synthetic scenarios as part of the same development work. Identify
the required starting states during design, update the scenarios with the
domain and schema changes, and make them available while the feature is being
developed. Include relevant success, failure and recovery states according to
the feature's impact. Document why no scenario change is needed when existing
data already covers the affected journey or the change has no user-facing
effect.

Verify the scenario through the affected applications and owning operations
before accepting the feature. Check persisted results and applicable permission,
financial and custody invariants. Record the evidence or the specific remaining
gap in the owning issue under [engineering acceptance](DEVELOPMENT.md#work-and-acceptance).

Keep scenario definitions compatible with the current product. Existing daily
data remains intact during ordinary refresh and restart. Provide an explicit,
scoped way to prepare newly needed scenarios in an existing local profile, or
use an isolated profile or an explicit reset when appropriate. Do not create
orders on every source save or silently reset a developer's market.

## Synthetic media and deletion

Photos, videos and audio created for local scenarios are disposable synthetic
data. Use fictional or appropriately licensed assets and keep real customer
media out of fixtures. Keep reusable scenario source assets separate from
their records in the local market. Resetting a confirmed owned profile removes
its local database and generated state. Starting it again recreates only the
media included in its current scenarios.

During ordinary restarts, preserve media edits and consent just like other
market data. Do not re-upload or overwrite a developer's changes on replay.
Use the owning domain's authorized upload and publication operations when
preparing media scenarios.

Deletion inside the product follows the media owner's rules. For Store
appearance, removing or replacing a draft image can discard an unused asset.
Published images remain available for authorized restoration even after they
are removed from a draft. Removing a public reference does not guarantee
physical deletion of historical media. Do not assume that inquiry or order
photos, videos or audio support individual deletion. Apply the relevant
access and retention rules to those records.

## Additional domain scenarios

The following explicit synthetic scenario files extend the daily market without overwriting edits on replay:

- `infra/dev/demo/gift-credits.sql` (`--gift-credits-demo`): seeds a synthetic gift credit (`250000 YER`, `pending_recipient_verification`) for `person_id=7101` referencing `مخبز التجربة`.
  To exercise payer confirmation in `tools/verify-gift-credits-browser.cjs`, use
  `BTHWANI_GIFT_CONFIRM_DEMO=1` and `GIFT_RECIPIENT_ID` for a registered synthetic
  recipient, such as `7102` in an all-app profile. The payer needs at least
  1000 minor units of available YER. The check issues an unfunded gift with
  that recipient preselected, drops the successful confirmation response in
  the browser, and verifies recovery on retry.
- `infra/dev/demo/loyalty-budget.sql` (`--loyalty-budget-demo`): seeds a funded campaign budget pool (`demo-seasonal-2026`, `100000 YER`). Use `--loyalty-earning-demo` alongside it to earn points through a settled synthetic order.
- `infra/dev/demo/external-delivery.sql` (`--external-delivery-demo`): seeds an external delivery fee quote for `مخبز التجربة` owned by `person_id=1` with zero external goods value stored.
- `infra/dev/demo/support-temp-access.sql` (`--support-temp-access-demo`): seeds an active temporary read-only support access grant issued by `person_id=5` targeting `person_id=7101` (`account` scope, 7200s TTL).
- `infra/dev/demo/support-conversations.sql` (`--support-conversations-demo`): creates one synthetic Customer order conversation through Support. Replay preserves subsequent replies and resolution. The browser verification opens this case from the all-cases list.
- `infra/dev/demo/reservations.sql` and `reservations-content.sql` (included in the default `development` profile, or selected with `--reservations-demo` for another profile): prepare fictional booking Stores and published offers, two rights-recorded reservation banners and an eligible short reservation Reel through the existing Merchant, Operator, Reservations and Content operations. Replay preserves later category, Store, offer and banner edits. The default `./dev live up all` profile includes this content so the Customer reservations discovery route has usable local content. Use `--no-market` to suppress default synthetic market preparation. Media sources are the repository-owned files in `infra/dev/demo/media/`.

With a fresh local profile prepared using `--support-conversations-demo`, set
`BTHWANI_SUPPORT_WRITE_DEMO=1` when running
`tools/verify-support-conversations-browser.cjs` to exercise the Operator reply and
resolution and verify both in Customer. The write journey consumes the open case.
Use a fresh disposable profile to repeat it. Without the flag the check is read-only.

## Schema changes and reset

Synthetic data may be deleted and recreated without owner approval in the confirmed disposable local profile. Update affected scenarios alongside domain or schema changes. A compatible migration may retain local data. An incompatible applied history requires a scoped reset and recreation under the [migration policy](DEVELOPMENT.md#development-and-test-data). Do not retain obsolete schemas or compatibility paths solely for synthetic records.

Reset is explicit and scoped to the selected owned profile. A failed seed must not silently erase the database. Persistent environments with real data or consumers require their authorized migration and recovery procedures.

## Isolation and verification

Keep credentials and generated state outside public source control. Provision only the owned local target. Use local simulated payment, mail and notification behavior. No production credentials, real transfers or external delivery are permitted. Synthetic actors retain normal authorization and financial constraints.

Verify a fresh market, repeated startup, preserved edits and consent, safe retry, scoped reset and reconstruction after schema changes. Check visible data and affected journeys in the applications, including durable results and applicable failure cases. Health checks alone do not establish journey acceptance. Isolated tests may start without the daily market.

## Local commands

Run `./dev live up all` to initialize the daily development market and start the four applications. Role-specific starts share the same market. Login files are printed by the command and remain outside Git.

Use `./dev live up all --no-market` to skip initialization without deleting existing data. Explicit test profiles omit the daily market by default. Use `./dev live up all --profile market-test --market` to initialize one in an isolated profile. Profiles share ports, so stop the active profile first.

Use `./dev live reset` to delete the owned daily profile. Start it again to rebuild the market. For a named profile, pass the same `--profile NAME` to reset and start. The optional `--delivery-demo` and `--wallet-demo` scenarios remain available.

Use `./dev live up all --shift-demo` to prepare an active synthetic Captain shift and the delivery scenario. Repeating it preserves the Captain's subsequent shift decisions. The shift expires after eight hours. Reset the isolated profile to recreate its initial state.

Use `./dev live up all --profile tip-test --tip-demo` in a fresh isolated profile to complete a synthetic delivery and passenger ride through their owning operations. The Customer can then voluntarily tip either journey. The completed ride also has a recorded rating that the Captain can appeal from ride history. Replays preserve completed journeys and tips. A conflicting shift or edited journey can require a fresh isolated profile.

Run `python3 -B infra/dev/verify-market.py` to verify initialization and replay in a disposable PostgreSQL container. This check uses synthetic identities without starting the application or identity provider. Verify affected browser journeys separately.

Use `./dev live up all --profile fare-test --fare-demo` to prepare a requested synthetic ride. The Captain submits an offer in ride history and the Customer selects it or explicitly enables a ceiling for new offers. Replaying the scenario preserves the existing request.

The fare scenario also prepares a separate request with route pins. Submit a
Captain offer for that request to review the captured distance and fare basis
before Customer selection. The request without pins demonstrates the disclosed
minimum-only basis.


The daily synthetic bakery enables preparation notes for its first fixed offer
and its measured date offer. Other offers remain disabled. The Merchant can
review the current identity and change permission, and the Customer can enter
an optional note during checkout. Market replay preserves later permission
changes. Use a scoped reset to restore the initial example.

The daily synthetic market excludes contact-only test Stores. The isolated
[contact fixture](../infra/dev/testdata/contact-only-store.sql) exercises
published fictional business numbers and contact-only behavior during market
verification. Contact-only publication remains available to eligible Merchants.

The synthetic bakery starts with a 25-minute preparation estimate. New orders
capture the configured version, and market replay preserves subsequent edits.
Existing orders without a captured estimate remain without one.

The daily bakery remains open by default. The explicit
[Store order intake scenario](../infra/dev/demo/store-order-intake.sql) accepts
the synthetic Operator subject in place of `@operator` and suspends the bakery
once through the owning operation. Replay preserves later Operator decisions.
The isolated market verification exercises suspension, public availability,
restoration and replay. Existing orders remain available for authorized work.

Use `./dev live up all --order-safety-demo` with the synthetic market to prepare
a paid order held for safety review. The [scenario](../infra/dev/demo/order-safety.sql)
creates the order through Checkout and Finance, then records the Operator hold
and Support escalation. Replaying preserves later reviews, releases and order
changes. Reset the local profile to recreate the initial scenario.

The [browser verification](../tools/verify-order-safety-browser.cjs) resolves and
releases the selected synthetic order. Run it against a fresh scenario with
`ORDER_ID`, `BTHWANI_SYNTHETIC_STATE` and `BTHWANI_AXE_PATH` set to the order
number, local profile state directory and local axe script respectively.
Set `BTHWANI_PLAYWRIGHT_MODULE` when Playwright is installed outside the
default local tool directory. The optional `BTHWANI_PORT` selects the local
gateway port. The [local load test](../infra/performance/synthetic-order-safety.js)
accepts a synthetic session cookie and authorized order IDs. Keep the cookie
in the local environment and remove it after the run.

Use `./dev live up all --profile custody-test --custody-return-demo` in a
fresh isolated profile to prepare a synthetic delivery held for safety after
Captain pickup. The Captain can request return and the Store owner can confirm
receipt. The hold remains for Support and financial review. The
[scenario](../infra/dev/demo/custody-return.sql) preserves subsequent decisions
on replay. A conflicting active assignment or changed shift can require a
fresh isolated profile.

Use `./dev live up all --profile reschedule-test --reschedule-demo` to
prepare an assigned synthetic delivery with an elapsed, previously coordinated
proposal. The Store can propose another window, the assigned Captain can
coordinate it, and the Customer can decide.
The [scenario](../infra/dev/demo/delivery-reschedule.sql) preserves subsequent
decisions on replay. Stop any profile occupying the local ports before starting
another. The [browser check](../tools/verify-delivery-reschedule-browser.cjs)
uses `ORDER_ID`, `CAPTAIN_COORDINATION=1`, `BTHWANI_SYNTHETIC_STATE` and
`BTHWANI_AXE_PATH`. Set `EXPECT_EXPIRED_WINDOW=1` on a fresh profile to
verify elapsed-window status, HTTP rejection and the replacement journey.

The [custody browser verification](../tools/verify-custody-return-browser.cjs)
uses the same environment variables as the safety browser verification above.
It requests and confirms the return, including lost-response recovery. Start
with a fresh isolated profile to repeat the complete journey.

Use `./dev live up all --profile cod-test --cod-discrepancy-demo` in a
fresh isolated profile to prepare two delivered cash orders for the Captain.
The Captain can confirm the expected amount or record the actual net cash for
Support and Finance review. The scenario uses a separate synthetic Store,
funds Captain coverage through a completed delivery and tip, and preserves
subsequent collections and reports on replay. Reset the isolated profile to
repeat the journey. A changed shift or disabled synthetic pay authority can
require a fresh profile.

The [COD browser verification](../tools/verify-cod-discrepancy-browser.cjs)
uses the local browser tools and synthetic state described above. It checks
exact collection, a discrepancy, a lost response, recovery after reload,
operator readback, Arabic layout and automated accessibility.

Use `./dev live up all --profile tracking-test --delivery-tracking-demo` in
an isolated profile to prepare an authorized synthetic Store delivery. The
Customer can create, replace, share and revoke its status link from the order
receipt. The recipient sees the delivery stage and expiry only. Replay preserves
the order and any subsequent sharing or custody decisions. Reset the isolated
profile to recreate the initial scenario.

Use `./dev live up all --profile ride-tracking-test --ride-tracking-demo` in
an isolated profile to prepare an active synthetic passenger ride. The Customer
can review the planned addresses, explicitly create a temporary link, share it
and revoke it. The public page shows the ride status and reviewed addresses
until expiry, revocation or the end of the ride. Replay preserves later changes.
Reset the isolated profile to recreate the initial journey.

### Lot expiry notifications

Start with `./dev live up merchant --lot-expiry-demo` to record a synthetic measured lot expiring in three days. The Merchant opts into a window in Store notifications. Replays preserve the receipt and subsequent edits. The alert does not change stock.

Start with `./dev live up merchant --unsafe-lot-demo` to prepare the synthetic
`UNSAFE-DEMO` lot in the bakery. Open its stock details and review the recorded
lots to confirm a sale stop. Replaying the scenario preserves the receipt and
any stop already recorded. Reset the local profile to repeat the initial journey.

Start with `./dev live up merchant --stock-advice-demo` to prepare a confirmed
internal transfer for the first fixed-unit bakery offer. Replaying preserves
receipts, losses and branch edits. Open stock details to review the advice.
The estimate remains unavailable until a complete observation day exists.

Start with `./dev live up merchant operator --private-image-demo` to prepare
private and public products for direct image upload. Replaying preserves their
image and offer edits.

The transfer discrepancy recovery browser check uses the same synthetic
`--stock-advice-demo` shipment. It records and rejects an excess discrepancy,
interrupts successful responses, and replays the original requests after a
reload. Each run retains a separate synthetic audit record. Approved stock
effects and concurrent review are covered by the isolated database verification.

Start with `./dev live up customer merchant operator --offer-alert-demo` to
prepare a dedicated synthetic Offer for price-drop and restock alerts. Replay
preserves the Offer's current edits. The browser verification requires the
explicit development database container in `BTHWANI_DEMO_DB_CONTAINER` and
the synthetic state and axe paths. It changes the dedicated Offer through
authorized Catalogue and Inventory commands, then restores its original
price and quantity. It stops if the starting values differ from the fixture.

Start with `./dev live up customer merchant operator --comparison-demo` to
prepare two fixed and one measured synthetic Offers with distinct Catalogue
attributes. Replay preserves later edits. The comparison browser check uses
marketplace product search and does not change prices or stock.

Start with `./dev live up customer merchant operator --bilingual-demo` for
synthetic bilingual fixed and measured Offers and a private product. The
scenario reuses comparison Offers and restores its designated text on replay.
The browser check verifies English search, customer details, Merchant and
Operator editing, lost-response recovery, Arabic layout and accessibility.

### Catalogue import recovery

Run `./dev live up merchant --import-demo` to prepare three synthetic
Catalogue identities. The third has an existing Store Offer. Use a CSV or
XLSX with the displayed titles and explicit unit, currency, price and stock.
The scenario uses stable identities and preserves ordinary edits on replay.
Reset the development profile before repeating a creation scenario from
scratch. The import browser verification also exercises partial progress and
a concurrent creation, then reviews only the remaining rows.

### Store intake readiness

Run `./dev live up merchant operator --readiness-demo` to prepare the
synthetic bakery in contact-only mode. The initial setup preserves subsequent
business-contact edits on replay. Review publication, marketplace consent,
order readiness and Operator suspension independently. Reset the development
profile to repeat the initial scenario from scratch.

### Published Store location review

Run `./dev live up merchant operator --location-review-demo` to prepare a
synthetic published bakery location and a pending change. Review it in Operator
Store Management with a reason. The Merchant can withdraw the public point
and any pending proposal immediately. A later point requires Operator approval.
Replaying setup preserves subsequent edits and decisions. Reset the development
profile to repeat the initial scenario.

### Store search readiness

Run `./dev live up merchant --store-search-demo` to publish a synthetic bilingual
About page for the bakery if it has no previous About decision. The Merchant
overview shows the current search metadata, language coverage, published images
and indexing preference, with links to their settings. Replaying setup preserves
subsequent edits and withdrawals. Reset the development profile to repeat the
initial scenario.

### Store staff invitations

Run `./dev live up all --staff-policy-demo` to initialize the synthetic
staff policy if none exists. Ordinary restarts preserve subsequent policy
changes and invitations. The owner issues a private, single-use code and the
recipient signs in, reviews the Store and role, and accepts explicitly.

The browser verification in `tools/verify-store-staff-browser.cjs` can use
`BTHWANI_VERIFY_FRESH_STAFF=1` to register a new synthetic identity after
issuance. It revokes the test grant and restores policy and preparation
values. The new synthetic identity and audit history remain in the local
profile. Reset the profile to remove them when needed.

### Checkout schedule boundaries

Use the synthetic market's Store settings and Offer ordering hours to configure
independent schedules. Platform city hours are managed in Operator geography.
The isolated database verification includes Store, Offer, coverage and platform
policy cases. Run `BTHWANI_VERIFY_SCHEDULE_BOUNDARY=1 python3 -B tools/verify-database.py`
to also verify checkout across a real minute boundary. This optional check can
wait up to one minute and uses a disposable database.

### Store ownership transfer

Run `./dev live up merchant operator --store-ownership-demo` to prepare a
second active synthetic Merchant for the bakery transfer. The Operator Store
Management transfer form accepts the new Merchant ID and verification,
consent and obligations-review references. The second Merchant is the
synthetic Customer (person 7101); find its Merchant ID in Operator Merchant
management. The same synthetic identity can sign in to Merchant. Replaying
setup preserves admission decisions, ownership and transfer receipts. Reset
the development profile to repeat the original transfer.

### Merchant financial agreement

Run `./dev live up merchant --merchant-agreement-demo` to add a synthetic
agreement awaiting the bakery owner's consent. Open Finance in Merchant.
Replaying setup preserves the recorded consent. Reset the profile to repeat
the initial consent journey. The example cannot activate real financial terms.

Use `./dev live up all --profile developer-test --developer-demo` to grant
synthetic Operator integration permissions for the example Store and create a
local webhook signing key. The [developer browser check](../tools/verify-developer-integration-browser.cjs)
uses `BTHWANI_SYNTHETIC_STATE`, `ORDER_ID`, `STORE_ID` and
`ORDER_REVISION`. Supply an accepted synthetic order belonging to the Store.
The check marks it ready, verifies scoped access and signed delivery after a
retry, and revokes the credentials and endpoint it creates. Allow up to 90
seconds for the retry. Use a fresh isolated profile to repeat the transition.

The [credential lifecycle browser check](../tools/verify-developer-credentials-browser.cjs)
uses `BTHWANI_SYNTHETIC_STATE` and `STORE_ID` with the same developer profile.
It verifies concurrent rotation, expiry and recovery after a lost rotation
response. It revokes only the credentials created by the check.

The [creation recovery browser check](../tools/verify-developer-creation-recovery-browser.cjs)
uses the same developer profile and `BTHWANI_SYNTHETIC_STATE` and `STORE_ID`.
It loses credential and webhook creation responses, revokes the identified
resources, and verifies that a closed request cannot create a late resource.

### System observability

Run `./dev live up operator --profile development` and open **إدارة المنصة → مراقبة النظام**.
The local synthetic Operator receives the separate read grant. Revoked grants
are never restored by replay. Metrics and sampled traces remain in process
memory and reset on API restart. The first complete time window needs its
requested duration to accumulate.

The local PostgreSQL container preloads `pg_stat_statements`. A separate
read-only role can execute the redacted diagnostic function. The application
runtime receives no collector privilege. Missing extension, credentials or
collection failures leave product operations available and mark the statistics
unavailable or partial. Production installation, access and export require
separate qualification and approval.

### Case-bound Store support access

Use `./dev live up all --store-support-access-demo` to prepare a completed synthetic order and a Customer warranty case with captured published Store terms. The Operator opens the case in Support and requests access. The Merchant owner selects the request from Orders, reviews the scope and grants read-only access for a bounded period. The Operator explicitly reads the authorized item projection, and the Merchant can inspect the read history. Revoke from the Merchant workspace and verify the next read is denied. Replaying the scenario preserves the case and owner decisions. Reset the local synthetic profile to repeat from a clean state.

### Captain services and separate Merchant accounts

Run `./dev live up captain operator --captain-service-demo --fare-demo` to
prepare synthetic delivery and passenger Captains. The protected local state
directory contains `captain.txt` and `captain-passenger.txt` for sign-in.
The delivery Captain has a verified motorcycle. The passenger Captain has
a synthetic car. They share the Captain role, and their approved service
controls which work they can receive. The fare scenario provides a passenger
ride for testing when the passenger Captain becomes available.

The same flag provisions a separate Merchant identity in `merchant-other.txt`.
Use `./dev live up merchant --captain-service-demo` to prepare the regular
Merchant login as well. The second Merchant initially has no Store access.
Grant activity-specific access through the normal product workflows. Local
account provisioning never grants access to production.
