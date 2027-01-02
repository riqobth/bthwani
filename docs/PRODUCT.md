# BTHWANI — Product direction

This document owns durable product requirements and scope, not implementation status, a fixed backlog or approval of commercial terms. Discover actual capabilities from owning source, contracts, tests and runtime. Keep detailed executable rules and verification at their existing owners, not in parallel product engines or governance.

The owner-approved behavioral decisions and their rationale are recorded in the
[owner decision record](BTHWANI-PRODUCT-AUDIT.ar.md), including its unnumbered
decisions. Apply those details to the relevant product journeys and domain
contracts. Historical implementation reports and reference comparisons do not establish current acceptance. Actual commercial terms, legal agreements,
provider activation, spending and other protected decisions require the specific
authorization identified in the decision record. Resolve conflicting requirements at their
owning documents.

Product approval and development permission are separate. Local development may
implement and verify complete simulated journeys with synthetic data and
configurable example values under [local development](DEVELOPMENT.md#local-development).
Experiments do not change the approved product scope or activate a commercial
offering. Use explicit synthetic assumptions to complete local journeys without
waiting for real prices, cities, providers or contracts. Preserve authorization,
financial and custody invariants in the simulated behavior.

## Product direction and reference scope

BTHWANI is a new independent multi-service product for Yemen: commerce, restaurants, delivery/logistics, passenger transport and future services. Build in a new single product repository and independent architecture through AI-Native Greenfield Engineering. Greenfield describes the foundation, not a requirement to reinvent mature implementations. Select lawful solutions by responsibility, not by project name, inherited architecture or language.

Product completeness is measured against all approved BTHWANI requirements and
role journeys. Trace each requirement to its owning domain, implementation and
acceptance evidence, or record its remaining work or approved deferral. Review
relevant references in the other direction to discover useful missing capabilities.
A reference capability is a candidate until its fit and scope are decided.
Record material candidates and decisions at their existing owners. Preserve
BTHWANI-specific capabilities when replacing an implementation.

Preserve the existing BTHWANI Fleetbase-derived portfolio, its unique work, tests, contracts, data/configuration and recovery outside this repository as valuable research assets. Map its capability breadth to admitted product requirements, candidate solutions, gaps or justified deferrals: FleetOps (orders, dispatch, fleet/vehicles, routes, geofences, maintenance, fuel, telematics and proof); Storefront (stores, marketplace networks, catalogues, offers, carts, checkout, payments, promotions, reviews, analytics, mobile stores); Pallet (stock, warehouses, kits, lots, expiry, counts, transfers, supplier and purchase-order records); Ledger (double-entry accounts, wallets, invoices, cash handover, reporting, gateways); Core API/IAM (identity, organizations, roles, authorization, sessions); legacy Rider, Captain and Customer apps and public Web experiences; AI, Socket, routing, optimization, SDKs, integration/extension and development capabilities. This is non-exhaustive reference knowledge, not implemented or accepted new-product behavior. Do not silently omit agreed capabilities, or make qualification of the inherited stack or every upstream feature a prerequisite for new development.

Use Fleetbase as the first external reference for responsibilities it covers. Compare qualified specialized alternatives and select the best fit for BTHWANI. Fleetbase sets no quality ceiling. Discover reference capabilities when their domains are affected. Trace meaningful requirements to exact reference repository/revision/path and behavior where relevant; distinguish observed capability from inference and new requirement. Record admitted, deferred, rejected or unresolved scope with reasons in the existing work item or owning specification, not a parallel inventory. Preserve approved requirements; do not copy historical acceptance or count old proof IDs as completion. Additional discovery leads include configurable logistics workflows/order types, shift/planning, route manifests and maintenance; stock receipts, sales flows, lots, kits and transfer discrepancies; invoice/tax/reporting, accounting integrations and collection evidence; operational console surfaces, fleet telematics and device protocols. These are discovery leads, not verified parity, guaranteed initial-release requirements or accepted implementations.

The [reference table](ARCHITECTURE.md#reference-driven-adoption) also identifies
specialized commerce, finance, mobility, operations, design and market sources.
Use them for the listed responsibilities when they improve the decision. Their
inclusion permits evaluation and does not approve new product scope or
unqualified reuse. Choose the best qualified solution under BTHWANI's
requirements and domain ownership.

Sambthwani, Samrim and bthwani-work-tracking are ideas, requirements and experience only; never import their code, schemas, tests, credentials, configuration, architecture, old engines or governance. Existing Fleetbase-derived BTHWANI sources and other open-source projects are distinct candidates for learning, reuse, adoption, adaptation, composition, extension, improvement or independent implementation after qualification. Public repository visibility is owner-directed; it is not an outbound license grant or approval to publish private or third-party material. Preserve applicable rights, notices and provenance; protected commercial/legal decisions remain with the owner.

City operating schedules are configured independently in Asia/Aden time.
A Merchant explicitly selects an active canonical city for each Store. When
a platform city schedule applies, the Store can pause delivery only (the
default) or all new orders outside those hours. Pickup remains possible under
the delivery-only policy when the Store itself is open and supports pickup.
An unbound Store must select an active city before taking new orders once any
city schedule is enabled. Existing orders and receipt recovery remain
available. Show only configured city hours and support overnight intervals.
The [owner decision](BTHWANI-PRODUCT-AUDIT.ar.md) records the scope.

## Platform policies and daily operations

Place Captain Management under Operations in Operator. Its joining view lets
authorized staff review prospective Captains and record contact attempts, with
direct access from the Operations summary when new submissions need attention.
Keep daily order handling in Order Management. Captain eligibility review and
approved Captain records remain in Captain Management, with permissions for
each action. Provide a public interest form in the Captain app to collect minimal
contact and vehicle information with a clear purpose and receipt. Submission
does not create an account, grant the Captain role or authorize dispatch.
Verified identity and the owning eligibility decision are required before
activation. Show applicants the next authorized step and reuse verified
context where appropriate. Availability and assignment remain separate.
The Policy Center links to the responsible domain for applicable rules.
Merchant Business Management covers the Merchant's authorized Stores.
It manages Store-affiliated Captain invitations and memberships within the
Store's scope. Platform Captain recruitment, eligibility approval and general
dispatch remain in Operator Operations. Selecting a platform Captain for an
order does not create Store membership.
See the [owner decision](BTHWANI-PRODUCT-AUDIT.ar.md#قرار-المالك-بشأن-انضمام-الكباتن-وموقعه-في-التشغيل).

The authorized primary Operator manages the broad rules that govern how services are offered. Each rule is managed in its responsible domain workspace, in a distinct management view when it requires authority beyond routine work. The Policy Center provides a permission-scoped reference to effective and shared rules, showing their scope, responsible domain, permitted changes and available publication or history information. It links to the same domain editor. Expose sensitive changes only to the authority required for that decision. Routine staff work stays in the relevant Orders, Finance, Fulfillment, Store or other workspace, with no policy visit required.

Merchants manage their own authorized Store settings in the relevant Store workflows. Show platform restrictions and the reason for unavailable options in context. Do not add a general Merchant policy console. Customers and Captains see the applicable outcome and an appropriate explanation in their own journeys. Distinguish platform policy, local settings and fixed safeguards. Introduce adjustable rules for demonstrated business needs and keep technical details out of daily work. Commercial, legal and privacy decisions remain subject to owner authorization.

## Product vocabulary

Use these canonical product terms consistently in requirements, UI copy/localization, domain and API identifiers, tests and work items. Preserve distinct meanings even when the same person holds multiple roles. Do not introduce an upstream synonym or a second term for the same concept. Use العميل for Customer in Arabic, not the alternative colloquial term; use التاجر for Merchant (Store owner). Distinguish the role, its application, legal/business identity and resource explicitly when needed. No naming convention grants authorization.

| English | Arabic | Meaning |
| --- | --- | --- |
| Customer | العميل | Person using BTHWANI services in an admitted Customer role; not automatically the purchaser, payer or recipient of a particular operation. One Customer application on Web, Android and iOS. |
| Merchant | التاجر | Store owner in an admitted merchant role; one Merchant application. Ownership, business identity and delegated management grants are distinct. |
| Store | المتجر | Commercial resource owned by a Merchant, not an actor, account, wallet or application. |
| Captain | الكابتن | Eligible actor carrying out delivery or passenger transport tasks; not the passenger. |
| Operator | المشغل | Authorized platform operations or administration actor; not automatically an employee of a Store or its owner. |
| FieldMarketer | المسوق الميداني | Deferred marketing/referral role and application; not an additional active application. |
| Employee | الموظف | Worker associated with an employer under scoped grants; employment alone conveys no ownership or privileged role. |
| User | المستخدم | Generic term for a user of the system, not a business role or separate identity authority. |
| Person | الشخص | Stable human identity; independently admitted roles may coexist. |
| Account | الحساب | Access/account record associated with identity; not a synonym for Store or a role. |
| Passenger | الراكب | Person travelling in a ride, not necessarily its booker or payer. |
| Recipient | المستلم | Intended recipient of a delivery or service; not automatically its purchaser or payer. |
| Purchaser | المشتري | Actor making a purchase or booking, distinct from its recipient and payer where applicable. |
| Payer | الدافع | Actor who authorizes or funds a payment; distinct from purchaser, recipient and the payment account where applicable. |

Technical API client/consumer means software consuming a contract, not a Customer role. A direct link, marketplace discovery surface, logistics service, customer account section or Web/native target is not a separate application or actor. Rider and Customer Web are legacy application names, not new application names or role synonyms. Passenger transport and public Web pages are capabilities/surfaces of Customer. Evaluate its individual capabilities and assign each to the appropriate existing product domain and authorized surface. The Customer-facing functions belong inside Customer, on Web and mobile; Store management belongs in Merchant where applicable, and authorized platform administration belongs in Operator. Do not infer privileges or copy legacy routes/roles merely from names.

### Shared Merchant experience for commerce and bookings

Keep one Merchant account, application and Store management environment.
Use the existing product vocabulary and shared section names. Store activity
and explicit permissions determine which tools are available. Do not infer
capabilities from a category name or create a separate role for each activity.

Use one primary activity as the default for Store setup and Operator review.
Shopping and delivery or Offers and Reservations determines the usual workflow.
An authorized Merchant should be able to set up a booking-only Store without
selecting an unrelated shopping category. Keep activity approval and readiness
visible. Preserve access to existing orders and reservations when an activity
is paused or its eligibility changes.

Keep the ability to support both activities under the same identity for the
uncommon Store that needs them. Make this an optional extension of the existing
Store, with separate eligibility for each activity. Do not require every
Merchant or Operator to complete additional steps for the combined case.
The Operator reviews the primary activity in the existing Store workspace.

Show Products and Inventory for enabled product sales and Offers and
Reservations for approved bookings, subject to the user's Store grants.
Keep Orders, Store Settings and Finance names consistent. Provide a clear
way for the authorized Merchant to find new booking requests and act on them.
Use shared controls where their behavior fits. Booking dates and capacity
follow the reservation rules, including confirmation, cancellation and safe
retry. Prevent overlapping confirmations from exceeding the capacity of the
same bookable resource. If multiple offers share a resource, account for
their shared capacity before enabling that arrangement.

For discovery, support a main category and an optional child category for
shopping and bookings. A parent opens all eligible results in its children.
A child narrows the results to that type. Categories without children open
results directly. Keep Product categories and Store merchandising sections
distinct from business discovery categories. Customers can search directly
without traversing the category levels.

For the initial booking flow, use one offer per identified bookable resource.
An exclusive chalet or photographer has capacity one for overlapping periods.
An explicitly interchangeable pool may use a capacity greater than one within
one offer. Do not sell the same resource through multiple offers until shared
capacity across offers is supported. Recheck availability atomically on
confirmation and allow adjacent periods.

Verify a product-only Store and a booking-only Store as the primary journeys.
Verify a Store with both activities as a separate optional case. Include staff
access, changes to eligibility, concurrent
confirmations, past dates, retries and historical readback. Booking requests
remain separate from Store Orders and create no payment or ledger entry
under the current approved booking flow.

## Four active application targets

| Application | Technology and platforms | Responsibility |
| --- | --- | --- |
| Customer | Expo / React Native / TypeScript; Web, Android, iOS | One customer experience for commerce, restaurants, delivery, passenger rides and other admitted services; discovery, account, addresses, purchase, service booking, tracking, communication, payments, receipts and support. |
| Merchant | Expo / React Native / TypeScript; Web, Android, iOS | One application to register, select and manage eligible Stores, shared catalogue selection, offers/prices, stock, schedule, order processing, staff and affiliated Captains, content, appearance and authorized financial reads. |
| Captain | Expo / React Native / TypeScript; Web, Android, iOS | One task-focused experience for delivery and passenger missions, availability, offers, acceptance, navigation, tracking, custody, proof, exceptions, collection, authorized balances and earnings. |
| Operator | React DOM / TypeScript / Vite; Web | One console for existing administration, operations, fleets/logistics, commerce, warehousing, finance, security, support, policy, content, design and development administration. |

For each Expo application use one source/application and the same user-facing capability, identity, routes, contracts, business behavior and visual experience on Web and mobile, responsive to viewport/input and platform capabilities; no separate web product, duplicated navigation or business logic. Native-only hardware/background APIs require a qualified platform adapter and honest limitations; do not promise browser equivalence for OS capabilities that browsers cannot supply. Preserve native tracking, permissions, camera, navigation, notifications, offline and recovery behavior; do not silently omit required journeys. Expo uses Metro for all its targets; Vite is for Operator, not an additional Expo bundler. No Next.js in the target. No extra app per service, market channel or device.

Build new Customer and Captain Expo apps, selectively adopting qualified current assets when beneficial. Implement required Rider functions inside Customer (pickup/drop-off, fare/class/vehicle selection, booking, matching, ETA/live tracking, chat, safety, final fare, receipts, rating, history and recovery). Keep «وصل لي», its quotes, saved addresses and related support within Customer. Place authorized operational management in Operator. Implement required public links, catalog/search, checkout, branding, metadata/SEO, sharing, safe server-side API access and account behavior within Customer Expo Web. Qualify public route delivery/rendering, indexability, accessibility, deep links, caching and security. No standalone public storefront product, Next.js, Ember or Rider target. Retain legacy applications outside this repository as reference assets, not fallback dependencies. Merchant and Operator use the new product's authoritative domains and contracts; Operator covers required operational tools, routes, permissions and behaviors learned from the existing Console. No separate commerce backend. Do not expose privileged application keys or rely on client-side role checks. Preserve independent build units, not independent product silos.

## Commerce, Stores and fulfilment

### Stores and public channels

Published Offers follow the Store's market visibility setting. Do not add
per-Offer market visibility controls. The Merchant can withdraw an Offer
under the existing publication rules.

- Merchants can publish Store information, returns and warranty pages using the shared content capability. Show the applicable published terms before purchase. Provide a tabbed editor covering About, Returns/Exchanges, Warranty, FAQ, Privacy and Order Terms, with local drafts, effective version timestamps and an empty-page warning. Offer personal pins for frequently used Merchant workspace destinations.
- A Store owner may grant Support temporary read-only access for a bounded period with an audit trail and immediate revocation.
- Provide an SEO readiness checklist (titles, descriptions, languages, images and repair links) for public Store pages without promising search rankings. Do not inject third-party advertising pixels automatically into public Store pages without explicit privacy approval and scoped consent.
- Unify global search inside the Merchant workspace scoped to the current Store (orders, products, coupons, pages), and gate quick actions strictly by current role permissions.
- Expose Merchant order status filter tabs (new, preparing, in transit, delivered-uncollected, completed, plus overflow states) and analytical Customer segments without bulk export of personal contact details.
- Separate personal notification preferences (security, sessions, invoices) from per-Store operational alerts, with an optional local order-ring test.
- Separate platform fee/subscription invoices and Merchant payables from Store sales proceeds and settlements.
- Never interpret an empty stock quantity field in forms or imports as unlimited stock; require an explicit quantity.
- Allow Merchant appearance drafts to hide, show and reorder approved Store sections (welcome, banner, categories, products, offers, contact) before review, with light and dark Arabic color/font contrast previews grounded in BTHWANI's design system.
- Show invited Store staff who have not yet signed in as pending first login with immediate revocation.
- Provide Store review tabs (all, pending review, published, rejected) without granting Merchants rights to edit Customer review text.
- Show a concise missing-fields checklist linked to its fields before publishing a new product, and support an ordered multi-image product gallery with one clear primary image and rights review.
- Require preview and confirmation before bulk enable/disable actions on Catalogue offers (no silent hard delete).
- Show subscription usage and plan limits inside billing when applicable, separate from Store sales proceeds.
- Support shareable campaign links for anonymous visit-source attribution without unverified causal claims or personal data exposure.
- Allow collapsible Merchant sidebar navigation and per-account local pin favorites on Web.

- Suspending a Store stops new orders. Existing orders may continue where safe and authorized. Route affected orders to support and stop their fulfillment when required for safety.

- Changing a Store's display name keeps its existing public URL and shared QR links stable. Validate the display name under the Store naming rules, blocking duplicate names in the applicable scope and routing close matches for Operator review.

- One stable Merchant identity can own multiple Stores. Distinguish Store ownership from delegated management: authorized managers and employees may manage Stores only within explicit scoped grants, without becoming owners by implication. Only the Store owner may accept new financial agreements or change the official collection wallet. A Store is a resource, not a person, role, separate app or wallet. Registration, draft, publication, eligibility, active hours/schedule, pause/closure, service geography, available Offer, fulfilment readiness and financial agreement are independent facts. Scoped invitations/delegation are finite, attributable and revocable; one verified actor may hold several eligible roles, not duplicate accounts. Protect private context on account/Store change.
  A temporary Store closure with a configured reopening time reopens automatically when that time arrives if regular operating hours and eligibility still hold; notify the Merchant and allow extending the closure.
  Updating a published Store's map location requires Operator approval; confirmed orders continue unaffected during review, and the approved location applies to subsequent discovery and orders.
  Closing a Store permanently stops new orders immediately and stays pending while returns, warranties or disputes remain open, preserving order and financial history.

- An authorized Operator changes Store ownership directly from Store Management by selecting the new owner's existing Merchant account and confirming the change once. The Operator verifies the parties' consent and reviews current outstanding obligations in the same screen. Do not add a Merchant-facing proposal or consent journey. Record the Operator, prior and new owner, reason, confirmation and obligations snapshot. Preserve the Store and its order and financial history, and update access for both owners with the transfer.

- Merchant registration can reuse the same verified person identity previously admitted as Customer; separate role admission from Store creation, commercial consent and publication. Use appropriate classification, city, address/location, category/vertical and operating eligibility. Local scenarios may use synthetic stock, hours and approvals. Real publication must use the applicable verified information and authorization. Store classification, commercial type, taxonomy, merchandising sections and geographic serviceability have distinct meanings; do not overload one field or force unnecessary hierarchy.

- Guide an authorized Merchant through Store setup in order: Store identity, active platform category and business activity, contact and location, then review and explicit publication. Reuse verified account information with correction where appropriate. Allow an optional logo, description and public social links. Offer map selection and manual address entry with a clear recovery path. Keep private account contact separate from explicitly published business contact. Save and resume the authorized draft without creating duplicate Stores.
- Present the next useful actions in Store Management after review or publication, including missing operating hours, fulfillment settings, eligible offers and financial agreement where applicable. Show publication, marketplace inclusion, order readiness and financial status separately. Contact-only publication remains possible where eligible. Use existing domain requirements to explain blockers and link directly to their owners. AI suggestions are optional, editable and never required for setup or approval. Synthetic examples stay in local development and never become live business data automatically. See the [owner decision](BTHWANI-PRODUCT-AUDIT.ar.md#قرار-المالك-بشأن-تهيئة-المتجر-وإدارة-الأعمال).

- A Store has one public URL and shares its page, catalogue, cart, checkout, orders, payment, identity and stock across direct access and marketplace discovery. The Merchant controls one option, “إظهار متجري في سوق بثواني”. When enabled, the Store appears in the market after publication eligibility is met. Disabling it preserves the direct link, history and obligations. Market inclusion does not imply operational availability or financial terms. Direct access does not bypass publication, Offer, serviceability or checkout rules.

- A Store has a distinctive public name under the BTHWANI domain. Validate uniqueness and safe naming. Public access exposes published information only and never grants management access. Market discovery and direct links share the same Store. Merchant market opt-in and external search-indexing preference are independent, and both remain subject to publication eligibility. Withdrawing either preference preserves the other preference, the direct link where publication allows it, and existing order obligations. Present the seller, fulfillment provider, applicable fees and return conditions before confirmation.

An eligible business may publish a contact-only Store profile in the market
without offering checkout. Reuse the Store, its public page and Catalogue where
applicable. Publication and purchase eligibility remain separate. The Merchant
may choose to publish a business phone or a WhatsApp contact link. Use only
explicitly published business contact details. Opening a link does not require
an external inbox integration.

Where Stores are known branches of the same business and the Customer's
location is available, suggest the nearest eligible branch. Let the Customer choose another
branch and show its own prices. Keep each Store's identity,
stock and commitments distinct.

### Discovery and catalogue

- Customers can opt in to a notification when an unavailable Store Offer becomes available again. Recheck availability and link to the current offer.

Customers may also opt in to a price-drop alert for a specific Store Offer.
Use the same notification capability, check the current eligible price and
availability, and respect cancellation and notification preferences.

Use the shared product and Store links for sharing. Store and platform loyalty programs use one loyalty capability with scoped rules, rewards and funding. Show customers their earned points and eligible redemption choices. Record earning, redemption and return adjustments consistently. Points remain separate from wallet money. Merchants configure their programs through the same capability.

Points earned under a Store program are redeemable at that Store. Platform
program points are redeemable at eligible Stores. Record funding separately
from redemption scope. Do not expire points automatically in the initial scope.
A future expiry rule requires advance disclosure and approval.
Points accrue only on eligible goods value after discounts; exclude delivery
fees, tips and gift-credit purchases. For gift orders, the payer earns any
eligible points. Apply the existing combination rules to points and coupons.
When a Customer returns an order whose earned points were already spent,
deduct only the available balance and refer exceptional shortages to Support
and Finance without creating a negative point balance or Customer debt.
Stopping a Store loyalty program stops new earning while preserving existing
points under the applicable agreement and Support policy.
Attribute a Customer referral to the first valid referral linked to
registration to prevent duplicate rewards.

Show relevant complementary products from the same Store. Let the Merchant
select them, with suggestions from the current Catalogue when no selection
exists. Use the existing Offer, price and checkout rules for each selection.
Keep alternative-product suggestions inside a Store page scoped to that
Store's own Offers; cross-Store comparisons remain in marketplace search.

An authorized Merchant may set an optional maximum purchase quantity per
Offer per order. This is a sales limit, independent of stock. Do not reveal
stock quantities or track a customer's purchase history for this limit.

Show Merchant-declared food allergen information from the current Catalogue
and Store Offer where supplied. Mark missing information as unknown. Never
infer or guarantee that a product is allergen-free from missing data.

Allow a Store to schedule when its Offers can be ordered, independently of
Store opening hours and delivery coverage. For example, a breakfast item may
be orderable only during the Store's breakfast hours. Check the applicable
schedule at display and confirmation without exposing stock quantities.

- A Customer may review a genuinely delivered order even after a full refund. Apply the usual review eligibility and moderation rules.

Allow an optional photo on an eligible review through the existing media and
moderation process. Publish only approved photos. Review video is deferred.

- An authorized Merchant can reply to a review or report abusive content for
  moderation. The Merchant cannot remove the Customer's review.

Keep product, Store and delivery ratings distinct and tied to the eligible
completed experience. A rating of one subject must not be presented as a
rating of another.

- When a published review is edited, retain the last approved version until the edit is reviewed. The Customer may withdraw the review, and authorized moderation may remove violating content at any time.

- Platform Operators own discovery categories and the hierarchical Product taxonomy. Operators control names, icons, ordering, visibility and destinations for Store discovery, «وصل لي», rides and assisted global shopping. They assign Store destinations to Stores. Merchants select an active Store category during registration and an active Product category when proposing a product. They may request a missing Product category for Operator review. Merchants cannot create private categories. Customer discovery presents active categories in platform order and opens the configured journey. Product filters include descendant categories. Independent services retain their own authorization and journeys.

- One coherent Catalogue owns Product identity, Variant, typed attributes, identifiers/barcodes and shared product images. Operator manages these identities and imports. Identities may be shared or restricted to one Store. A Merchant proposes either scope for Operator review and can track the decision. A Store may request publication of its private product with explicit rights consent covering all variants and images. Operator approval publishes the reviewed version, and changed identities require renewed review.
- Merchant selects a Catalogue Variant for one Store-scoped SKU and Store Offer (price, unit, availability and stock reference). Shared and Store-private identities use the same model. Publication preserves identity, offers, stock and orders. Archive or deactivate an Offer that has historical orders instead of hard-deleting it so history and invoices remain intact. When a shared Catalogue image is replaced after review, keep prior order snapshots unchanged and notify affected Stores. Avoid duplicated product truth, ambiguous barcode substitution and unnecessary variant duplication for restaurant modifiers.
- Support discrete, measured and variable-measure goods, exact unit conversions, requested versus fulfilled quantities, explicit price basis, currency and versioned terms. Reject a standalone product priced at zero as a pricing error (missing or zero standalone prices cannot be published or ordered); offer free items only through explicit promotions or discounts with disclosed terms. Support required import/export, matching, preview/review, bulk operations, images, categories, availability, schedules and search/discovery. Reconcile existing identities with the central Catalogue and support Store categories, sections, favorites, popularity and eligible offers.

- Search Stores and products using Arabic normalization, alternative names and relevance ranking, with product barcodes and contextual filters. Keep a usable manual path without AI. A Store can organize one product in several sections without duplicating its price or stock. Support distinct Store logos, optional covers and product images with safe processing, publication rules and rights review.

Support optional Arabic and English names and descriptions for Store content
and products within the same canonical records, with Arabic primary. Let the
Merchant enter translations without requiring an external translation service.
Customers may compare the specifications and current prices of two or three
eligible products using their shared Catalogue attributes and Store Offers.

Evaluate optional image search against representative Catalogue images using a
locally hosted model qualified for commercial use. Derive the image search index
from the canonical Catalogue and refresh it when images change. Show similar
products with current eligible Store Offers and prices for Customer
selection. Measure match quality, latency and server CPU and memory use before
enablement. Defer if the results or resource use are unsuitable. No paid external
service or additional infrastructure purchase is authorized. Keep text and
barcode search available. Request image access only when needed and minimize
retention of Customer images.

- Keep category display names intact while normalizing Arabic search terms and
  aliases. Prevent ambiguous category aliases, including those of retired
  categories. Suggestions are read only and require Operator classification.
  Preserve historical assignments when a category is retired.
- Count only eligible published Offers in each Store section and hide empty
  sections by default in public views. Base "Most Ordered" rankings on
  completed orders in a disclosed rolling window (such as 7 or 30 days).
- Keep web product-list filters, sorting, price range and grid/list view mode
  in the URL for navigation and sharing. Show live search suggestions with
  unit, price and Store identity (no stock counts), and turn zero-result
  searches into clear recovery actions (clear filters, nearby categories and
  «وصل لي»). Mark missing optional product facts (nutrition, allergens,
  handling) as unknown rather than zero or guaranteed free.
- Keep promotional banner carousels manually controllable (previous/next,
  indicators, pause) and disable autoplay when reduced motion is enabled.
- Surface a quick service-shortcut bar on Customer home for active services
  (Stores, «وصل لي», Rides, Global Shopping, Pickup) and link the daily hours
  strip to the actual reason when a Store or city is closed or outside coverage.
- Support reusable "previous baskets" cards that safely revalidate price,
  availability and offers before confirmation. Compare delivery versus pickup
  costs and estimated time where available inside the basket, and identify the
  delivery price source (platform tariff, Store fee, Captain quote or
  conditional free delivery).
- Require explicit confirmation when switching city or service area might
  change available Stores or fees, without silently deleting saved baskets.
- Show strikethrough reference prices and savings only when backed by a stored
  verified reference price. Badge multi-variant products as having options
  before adding to the basket.
- Accept Arabic and Persian digits across search, order lookups, quantities and
  price inputs. Preserve search, filters, page and scroll position when
  returning from product or Store details.
- Keep general order/delivery notes separate from optional per-item food
  preparation notes. Keep inactive checkout steps hidden from accessibility
  trees and screen readers.

### Store stock

Keep stock quantities and stock-status labels internal to the Store. The
Customer app must not show counts, low-stock, in-stock or sold-out labels.
Revalidate the Store's current ability to fulfil the requested items at
checkout. If the purchase cannot proceed, explain that the item cannot be
ordered now and let the Customer review the basket. An explicitly requested
restock alert remains available through the shared notification capability.

- BTHWANI manages Store stock, availability, reservations, counts and physical stock movements. Merchants record quantities received into their stock. They may also record suppliers and externally agreed purchase orders, and track received and remaining quantities for internal Store administration. Receiving updates physical stock only for quantities actually received. BTHWANI does not send orders to suppliers or manage supplier negotiations or settlements.

- For each physical stock identity/location there is one authoritative stock writer. Use relevant Storefront Inventory and Pallet stock capabilities for transfers, batches, expiry and counts. Use the same physical stock for every published Store offer; aggregate demand referencing the same stock before an atomic reserve. Verify availability, concurrent holds, consumption, release, physical receipts, transfers, shortages, corrections and recovery. Distinguish physical stock, reserved, in-transit and unavailable stock. Preserve obligations on shortages; no artificial balances, silent negative/rounding or duplicate independently writable totals.

- Support Store import of Excel and CSV with column mapping, duplicate and error detection, review of matches and new items, and explicit approval before price or stock changes. Remember file mapping and resume interrupted imports without duplicate effects. AI suggestions are optional.

  Workbook preview chooses a visible sheet and rejects unsupported or unsafe
  files rather than silently truncating them. Preserve raw prices and advise
  storing barcodes as text. Match exact barcodes before offering name
  suggestions; neither preview nor a suggestion creates or updates an offer.
  Scope remembered mappings to the account, Store and service environment.

- Stock advice uses authorized stock evidence, counting shared stock
  once and excluding unavailable or expired stock. Show observed consumption,
  history coverage and confirmed internal transfers when available. Advice
  displays a suggested stock quantity only. Merchants record physical receipts
  themselves. Advice never creates a supplier order or purchase.
  Estimate demand as the ceiling of consumption × (lead days + coverage days)
  divided by complete observed days, capped at 28. Subtract
  saleable stock and confirmed internal transfers, with a minimum suggestion of zero.
  With no complete observation day, withhold the estimate. Unit changes
  invalidate old evidence even when the unit name later changes back.

- A Store owner can preview central bundle capacity from component offers, counting shared stock once and excluding expired lots. Save a named draft without changing stock or price. Publish or withdraw a recipe explicitly. Customers see current component prices and can add the components together; checkout revalidates and reserves actual stock. A prepacked bundle uses a separate output stock identity and records assembly movements once. The initial assembly scope excludes tracked lots and branch stock without explicit allocation. Withdrawing a recipe preserves existing carts and orders.

- Support Store stock locations, lots and expiry where needed, prioritize eligible lots nearing expiry, and keep unreceived transfers unavailable. Record expected and counted quantities, differences, reasons and approval; apply automatic approval only within authorized policy limits. For bundles, reserve and consume components once, or record assembly of prepacked stock without double counting.
- Support Merchant reorder-point alerts (without automatic supplier purchase
  orders), browser-printable barcode labels for approved SKUs/barcodes, and
  classified inter-branch transfer discrepancy reasons (short, damaged, over)
  with attributable review. Exclude multi-level bin/aisle/shelf management and
  supplier portals/EDI from scope.
- Support Storefront smart collections (for example newest or discounted offers),
  campaign total budget caps that pause campaigns when exhausted, and gentle
  promotional popups managed under Content/Promotions with immediate close,
  accessibility and non-intrusive frequency limits.
- Support standard CSV export of Store catalogue and order records with column
  selection, excluding bulk export of Customer contact details.
- Provide draft-order review/payment links that never reserve stock or money
  before Customer confirmation and payment.
- Enable delivery subscriptions and the prize wheel in local development with
  explicit synthetic values for complete end-to-end verification; real
  commercial pricing, money and legal activation remain subject to explicit
  owner approval.

- Exclude confirmed unsafe lots from sale using existing stock controls. Authorized Support can contact identifiable affected buyers when needed.

### Checkout and orders

For Store Orders, organize the primary Customer journey around checkout review
and the current order view. Checkout presents the selected fulfillment method,
eligible address or pickup location, items, applicable discounts, fees, payment
allocation and final total before confirmation. Reuse authorized saved context
and reveal optional controls when needed. Each Store retains its own order and
result when checkout includes multiple Stores.

The order view can bring together the recorded preparation and delivery stages,
payment status, order conversation, support and eligible post-completion
reviews. Show the next available action for the actual state. Present location
and arrival estimates only when authorized, current source data supports them.
Explain unavailable or stale tracking and preserve access to recovery. Keep
product, Store and delivery reviews distinct and optional. Additional screens or
dialogs may support address management, payment challenges, pickup and support
when those journeys require them. The number of screens is a design choice.

Apply the delivery minimum and any free-delivery threshold to each Store
Order's goods subtotal after eligible product and order discounts, before
delivery fees. Show the applicable condition before confirmation and recalculate
it when the basket or discounts change.

Where the Store agreement and platform rules permit cash on Customer Pickup,
the Customer may pay the Store in cash at collection. Record the authorized
collector and confirmed payment through Finance. Do not infer mixed payment
eligibility from this option.

Do not accept pre-orders for products not yet available for sale. Retain the
approved opt-in return-to-availability alert. Reusable shopping lists and
ordinary reordering remain available; automatic recurring product orders are
deferred.

Customers may share a shopping list by link. Share only the selected products
and any included quantities. Recipients review the current Store Offers and
can add them to their own basket. Do not expose private account information,
reserve stock or fix prices through the link.

Before the Store accepts an order, the Customer may propose changes to its
items or quantities where the payment state permits a safe revision. Show the
revised total and obtain explicit confirmation before replacing the original
commitment. Preserve the original on rejection or an unresolved attempt and
prevent duplicate orders or charges.
If the Customer changes the delivery address before Store acceptance to a zone
with a different delivery fee, recalculate the fee and obtain the payer's
explicit confirmation of the revised total before updating the order.

An authorized Merchant accepts Store orders manually after eligibility and
payment checks. Store orders have no automatic acceptance setting. If a Store
does not respond, notify it and escalate after the configured period. Apply cancellation and refunds
under the captured order policy without an automatic fee.

After acceptance, a Merchant may propose removing an unavailable item before
custody begins. Show the revised total to the authorized payer and obtain
consent before changing the order. Finance handles any eligible difference.
Use the existing replacement and Support paths for other cases. If item removal
drops a Store Order below a previously accepted free-delivery threshold, keep
the accepted free delivery and charge any difference to the party designated
by the agreement.

Offer an optional personal message with a product gift. Give its recipient
a gift receipt without prices, using the same order and receipt records.

For a product gift, the recipient may privately select their delivery address
through a secure link. Keep the address from the purchaser and show the
purchaser the delivery fee for confirmation before payment. The purchaser may
still enter an address they already know. Expired «اطلبه لي» and gift-address
selection links become invalid with an explanation and an option to request a
new link, without creating an order or holding money.

Keep one payer per Store Order. Shared lists and “اطلبه لي” remain available.
Group checkout with multiple payers is deferred.

Customers may report inaccurate product information through shared support.
Route the report to the Catalogue owner for review before changing published
product data.

Merchants can maintain the Store's preparation estimate. They can select
payment methods only from the methods allowed by platform policy and the
Store's agreement. Offer opt-in, configurable low-stock and expiring-lot
alerts to authorized Merchants through the shared notification capability.

Automatically apply the best eligible public discount under the existing
combination and funding rules. Show the applied discount before confirmation.
Private codes remain explicitly entered or selected by the Customer.

Support buy-X-get-Y promotions and partial or full delivery-fee discounts
through the same promotion capability. Show qualifying items, the reward and
the final charge before confirmation. Record the funding allocation through
Finance and preserve the Captain's agreed earnings. First-order eligibility
follows the sponsor's scope, with a Store's first purchase distinct from a
platform-wide first purchase. Do not automatically restore a first-order offer
after a delivered order is refunded; route exceptional cases to Support.
Permit customer-bound coupons alongside shared
codes and enforce the bound customer at redemption.
For returns involving buy-X-get-Y promotions, apply the disclosed offer terms
and the captured discount allocation without automatically imposing new fees.

Within platform policy, a Merchant may set an optional minimum purchase amount
for delivery. Show the requirement before confirmation. It does not apply to
pickup.

Where the Store offers pickup times, let the Customer choose an available time
and validate it at confirmation. A Customer may request a new delivery time
before preparation begins if another slot is available. Obtain Store approval
and show any changed fee for Customer acceptance before applying the change.
If the Store expects a delay, it may propose an available new time. Apply it
only after Customer acceptance and coordination with the assigned delivery
party. On rejection, follow the existing cancellation and Support policy.

Notify a Customer who has not collected a ready order. After the applicable
pickup period, route it to Support for a decision under the captured policy.
The deadline alone does not trigger a charge, cancellation or refund.
Changing delivery to pickup after confirmation uses cancellation and a new
order when the policy and stage permit it. Keep each Store's orders, prices
and stock separate when handling a request to use another branch.

For eligible fully prepaid orders, the Customer may explicitly request
delivery at the door where policy and safety permit it. Record appropriate
delivery proof and use the normal support path if delivery is unsafe or cannot
be completed. Restrict door-delivery proof photos to the authorized purchaser,
recipient, Support and Operator through a secure link; omit them from public
or simplified tracking links.
A Customer's delivery note may include an optional request to buy an item from
outside the Store. Keep any external purchase separate from the Store's
invoice and clarify extra amounts outside undocumented Store or platform
obligations.

Customers can keep reusable shopping lists of products and add them to a cart
when needed. Lists do not reserve stock or fix prices. Recheck current Store
Offers and availability before checkout.

The Customer may share a time-limited link to an eligible Store Order's
delivery status with a chosen recipient. Show only the tracking information
needed for that purpose. Exclude financial details and private account data.
Use the shared tracking and authorization capabilities and allow the Customer
to revoke access.

- Customers may choose an available future delivery slot offered by the Store and delivery service. Validate the slot at confirmation and show the agreed time.

A Merchant may prepare a phone-order draft and share a review link with the Customer. The Customer confirms the current price, delivery and payment before an order is placed. Customers may resume a saved basket and opt in to a single in-app reminder, which opens the basket with current prices and availability.

Support product gifts with a separate payer and recipient, and gift credit paid from the payer's wallet. Record credit and its use through the Finance ledger, subject to the applicable program terms. A shared product link can also be sent as “اطلبه لي” so another person can review and pay for the requested items for the sender. No charge or order is created until the payer confirms. Preserve recipient and payer permissions and existing refund rules.

For a gift-credit recipient without an account, invite them to register and
verify their identity before the payer confirms payment. Do not hold or debit
money while registration is pending. General discounts do not apply to the
purchase of gift credit in the initial scope.

A Merchant may buy from their own Store through the Customer app as an ordinary Customer. Use the same checkout, payment and order rules as for other Customers.

- When an item becomes unavailable after confirmation, ask the Customer about a replacement at that time. Do not require a replacement choice during checkout. If the Customer does not respond, wait for the applicable response window, then refer the case to authorized support under the order policy. Do not substitute without consent or automatically cancel the whole Store Order. Preserve unaffected orders.
- Where the Merchant permits it, allow an optional preparation note on a food
  item. A note cannot change the item's price or authorize additional charges.
- Where the captured return policy allows it, the Customer may return an
  eligible item directly to the original Store. Record receipt through the
  existing return and support process. Receipt alone does not authorize a
  refund, which remains subject to the Finance and return rules.
- For an ordinary post-delivery exchange, use the eligible return and a new
  purchase for the replacement. Preserve applicable warranty and exchange
  rights and the existing support remedies.
- For a gift or other order sent to another recipient, let the recipient confirm receipt and report a problem. Cancellation and changes to commitments belong to the purchaser or an explicitly authorized delegate. Changes to payment require the payer's authorization.

- For variable-measure goods, keep the requested quantity and price basis on the original order. The Merchant can propose a measured quantity before delivery is offered or custody begins. Show the authorized payer the original and proposed quantities, item amounts, discounts, payment allocation and total. Require explicit acceptance of the exact revision before changing obligations. A rejection or expired proposal leaves the original order intact and offers the applicable cancellation path. Show both the original and accepted quantities in the receipt. Never charge, release stock or change an assignment on an unconfirmed proposal. Where the payment, discount, return or stock allocation cannot be reconciled exactly, explain the limitation and retain the existing order.

- Service cities/zones, validated addresses/recipient, location/rate and method eligibility support discovery and checkout. One cart/checkout experience may contain multiple Stores where supported. One Store Order belongs to one Store; retain a parent intent and traceable independent child orders, immutable price/quantity/terms snapshots and authorized adjustments. Revalidate eligibility and price before commitment; separate estimates, reservation, payment allocation and confirmed order. Preserve successful children on partial failure, reconcile unknown effects by original identities before retries, compensate only affected obligations. Handle preparation, acceptance, changes, cancellation, refunds, disputes, contact and proof through the actual state and permissions.

  After a lost checkout or payment response, automatically perform bounded,
  read-only checks of the original attempt and offer a manual check. Keep an
  unresolved attempt pending without submitting a new charge or order. Show
  each Store's result separately. Once failure is confirmed, allow retry for
  that Store alone after reviewing its current terms. Preserve successful
  Store Orders and their receipts.
  When an electronic payment provider is temporarily unavailable, show the
  outage for that method and allow switching to another eligible method (such
  as cash where permitted) while preserving the basket.

### Delivery and responsibility

An eligible Merchant may request delivery of a sale made outside BTHWANI.
Platform policy controls availability by Store activity type and applicable
service area. Show the action to eligible Stores in the Merchant app. Prefill
the Store pickup location, collect the recipient and drop-off details needed
for delivery, show the applicable delivery quote, and ask the Merchant to
confirm. Use the existing Fulfillment, Captain and Finance capabilities.
The Merchant pays the delivery fee under the accepted agreement. The goods
sale remains outside BTHWANI. Do not collect the goods price, create a
Commerce sale, change stock, or count it as marketplace sales. Track external
delivery activity separately. Policy changes apply to new requests and
preserve existing commitments.

- BTHWANI policy selects the active pricing method for platform delivery. With the distance tariff, BTHWANI calculates the price. With Captain quotes, eligible Captains submit prices and the Customer selects an eligible quote. If no quote arrives, offer the distance tariff only where policy permits the fallback and ask the Customer to accept the price before proceeding.

- A Captain has one approved active service at a time. Delivery and shopping
  Captains use a verified motorcycle for Store deliveries, «وصل لي» and assisted shopping.
  Passenger Captains may handle passenger rides only. Applicants select their
  preferred service when joining, and Operations approves eligibility before
  activation. Captains may request a change from their account. Operations
  reviews the request after current work ends. Approval clears availability so
  the Captain explicitly goes online for the new service. Existing accounts
  without an approved service receive no new work until classified.
- Three fulfillment modes for eligible Store orders: BTHWANI Captain, Store-affiliated Captain, Customer Pickup. Separate relationship, method, agreement, collector and Captain standing/membership. Support Captain dispatch, delivery routing and merchant delivery options; qualified invitation/membership, availability, offer expiry, race-safe assignment, Store-to-Captain custody, pickup verification, final delivery proof, reassignment/exception recovery and authorized location visibility. No second effective assignment or premature reassignment/release of a custody obligation. Evaluate opportunity maps, presence freshness, retention, aggregate demand and privacy at the current owners. Do not inherit old numerical defaults as live policy.

- A Store may use BTHWANI Captains, its affiliated Captains or customer pickup where eligible. The Store manages its own Captains and their earnings under its agreement. BTHWANI manages its own delivery service and its actual system, payment, support and data obligations. A single complaint entry routes the case to the responsible party with scoped evidence and follow-up. Responsibility for a defect, delay, damage or failed delivery follows evidence, custody and agreed terms. A complaint alone does not authorize a deduction. Legal rights and obligations require independent review before activation.

- For BTHWANI delivery, automatic distribution remains the default. An authorized Merchant may choose a specific eligible, available BTHWANI Captain for an order. Show only permitted professional information and the applicable delivery cost before confirmation. The selection sends a time-limited offer for the Captain to accept or decline. Recheck eligibility and availability at acceptance and prevent conflicting assignments. On decline or expiry, allow the Merchant to select another eligible Captain or return to automatic distribution. Selection does not create Store affiliation or change financial responsibilities. Protect personal contact details and precise locations.

Keep ordinary Store delivery assignments to one order per task by default.
During peak demand, authorized Operations may assign more than one order to a
single Captain with independent custody and delivery records for each order.
The approved manual distribution of multiple assisted global-shopping orders
remains a separate workflow with independent custody and delivery records.
Support Captain shifts where configured, tied to availability and eligibility.
Define delivery zones and tariffs with geofences (polygons or circles), expand
automatic dispatch radius gradually when offers go unanswered, and pause
auto-assignment for Captains with stale location presence while notifying them.
Show an aggregated Demand Heatmap by area and time inside the Operator console
without exposing individual Customer locations.

Order Management is the Operator's daily workspace for Store orders. Show
actionable exceptions with their recorded reasons, applicable deadlines and
permitted next actions, alongside the ordinary order list. Let the Operator
open the affected order or area directly and return with the previous filters
and selection intact. Show related dispatch, support and finance context only
when relevant and authorized. Routine actions may be presented in the order
workspace through the owning domain's existing operation. Specialized work
opens its owner workspace with the order context carried forward.

Provide an operational map of current waiting delivery demand and eligible
available Captain coverage by area, with data freshness and a route to the
matching work. Keep historical demand by area and time distinguishable from
current operational pressure. Captain opportunity views show approximate,
aggregated opportunities and may show aggregate coverage where privacy and
reliable data permit. They never reveal individual Customers or other
Captains' locations. Precise task information is released only to authorized
participants for the applicable task phase. Opportunity estimates do not
guarantee assignment or income.

Prioritize interventions using recorded impact, deadlines and the applicable
domain rules. Explain the reason and offer only actions available in the
current context. If data is missing or stale, identify the limitation and
retain a manual path. Show the confirmed result of an intervention or its
pending/unknown status with recovery of the original operation. Automatic
dispatch remains the default. No conversational assistant is required for
these journeys.

- Store delivery can be free, fixed, distance/zone based or conditionally free within allowed settings. Platform delivery cost, the customer-facing fee and Captain earnings are distinct. Agreements identify who funds any difference. Support platform tariffs and quoted tasks with explicit acceptance. Use the same published Store for all eligible channels, and keep channel attribution unknown when it cannot be established. Market enrollment does not automatically select a fee model.

- If a destination change is requested after pickup, review it when safe and eligible. Recalculate the platform tariff by distance or review the special quote, as applicable. Show any change to customer fees, funding and Captain earnings to the authorized parties and obtain required acceptance before applying it. Preserve custody and the accepted terms. If the change is declined, keep the original destination when safe and feasible, or use the exception or return process.

- If a Captain cannot finish a delivery, report the issue and assign another eligible Captain when feasible. Confirm the custody transfer if the first Captain holds the order. Return it to the Store when delivery cannot be completed. Record each Captain's earned amount according to work performed and the applicable agreement. Captains own their vehicles and provide services independently; vehicle maintenance remains their responsibility.

- After a failed delivery attempt, Support may coordinate another attempt with
  the current custodian when safe and feasible. Otherwise follow the existing
  return process. Preserve custody and apply the captured fee rules.
- If a Customer revokes device location permission during an active order,
  continue fulfillment and tracking against the confirmed delivery address.
- Do not force a Captain app update in the middle of active custody or
  delivery except for a critical security defect; allow safe completion of the
  current task.
- After a Captain role is deactivated, keep read-only access to prior earnings
  records and receipts within the retention period, without permitting new
  assignments.

- Suspending a Captain stops new assignments immediately. Escalate any active
  task or ride to Support to arrange a safe completion or documented custody
  transfer rather than abandoning it.

- Do not automatically charge a Customer cancellation fee in the initial scope
  when a delivery or «وصل لي» order is cancelled after the Captain arrives at
  pickup. Review any Captain compensation through Support and Finance under
  the applicable agreement.

A Captain's location stop applies only to the sharing session that requested
it. Stopping an older device session cannot stop a newer one. Stop device
collection independently of the remote response and retain the scoped recovery
intent until the original operation is resolved.

### Independent services

Passenger booking is immediate in the initial scope. Defer scheduled passenger
rides until the immediate ride journey is stable and a separate decision
authorizes scheduling.

Do not automatically add a waiting fee to a passenger's accepted fare in the
initial scope. A future waiting-fee policy requires separate approval and
disclosure before the Customer accepts the fare.

Do not automatically charge a passenger cancellation fee in the initial scope.
Any future fee requires a separately approved policy disclosed before booking.

During a passenger ride, the passenger may request a destination change when
safe and eligible. The Captain proposes the revised fare. Show the change to
the authorized payer and obtain acceptance before applying the new destination
and price. If declined, preserve the original agreement where safe and use
the appropriate support path otherwise.

- During passenger rides, the Customer can voluntarily share a time-limited tracking link with a trusted person. Provide a visible safety entry point for the passenger and Captain to access available help, location sharing and support. Explain the actual response available.

- Passenger rides, point-to-point delivery, logistics and future services have independent business lifecycles; never force them into Stores, cart or commerce orders. Reuse permitted identity, finance, maps, dispatch, tracking, notifications and communications.

- Keep the Customer «وصل لي» request short. Collect pickup and drop-off locations and pins, recipient, and a brief item description. Access notes are optional. Do not use the word «طرود» in Customer-facing «وصل لي» copy. Keep cargo classification, policy review, quoting and operational handling in the Operator order-management workflow. Before publishing a quote or assigning a Captain, an authorized Operator records the item type, approximate size and weight, and fragile status under the current versioned policy. The request captures that policy and handling snapshot when the Operator classifies it. Returns use the captured version. A policy without return reasons disallows returns. Replays preserve the original commitment, and unassigned Captains do not receive private item details. No operating limits are assumed without configuration. If an item violates the declared description or captured policy at pickup, the Captain may refuse pickup with a documented reason and no penalty, notifying the Customer and Support.
- Support handling attributes (approximate weight, size class, fragile flag) in «وصل لي» to govern vehicle eligibility and pricing while keeping them hidden from unassigned Captains. Provide a one-tap pickup/drop-off swap that recalculates the quote and requires renewed confirmation before commitment.
- Provide a unified Captain arrival-bell alert inside the app and via push when arrival is confirmed, with a quick Customer reply ("I am coming"), rate limits and quiet-hours respect.
- Provide an interactive Captain document checklist by vehicle type (missing, under review, approved, rejected with reason) that preserves progress without requiring re-upload of approved items.
- Keep the safety center visible to both passenger and Captain during an active ride with an honest description of available help. Restrict temporary tracking links to status and permitted route only, excluding prices, payment methods, delivery-proof photos and account data.

- For passenger rides, let the Customer correct pickup and destination, including manual map selection when location access is denied. Eligible Captains submit their fares and the Customer selects an offer. Show the selected class, accepted fare and conditions before commitment, and explain any change requiring consent. The platform governs eligibility and offer limits. The Customer may explicitly enable automatic acceptance within a chosen price ceiling and turn it off. Booking for another passenger separates booker, payer and passenger, and shares trip details securely with the passenger. A Customer account may hold an additional simultaneous ride booked for another passenger when passenger identity, tracking and payment consent remain separate. Passenger ratings and comments shown to Captains omit the passenger's name and phone number; authorized Support may inspect context when reviewing abuse reports. Offer optional alerts for significant route deviation or unusual stops, with a way to request help. An alert does not establish an incident. Keep the Captain's task view focused on authorized trip information and the next safe action. Captain onboarding should explain required evidence by vehicle and document type, preserve progress and identify missing items for review. These flows must respect the existing eligibility and privacy rules. The [Waslny audit](audits/REFERENCE-INVENTORY.ar.md#waslny) provides interaction evidence.

- The Customer can use «وصل لي» to send items such as keys and documents between two locations. Require map locations and editable pins, with optional access notes. Keep the request concise and let order management complete cargo classification and pricing. Global shopping by request is a separate assisted purchase journey with product link, quantity and options, a reviewed itemized quote and customer acceptance before purchase. For local distribution of received global orders, the Operator manually selects an experienced Captain for multiple orders, with independent custody and delivery records for each. Ordinary nearby task offers remain a separate flow.

- For assisted global shopping, if the product price falls before purchase, pass the saving to the Customer and show the revised itemized quote. If only part of the requested quantity is available, offer the available quantity with revised fees and require Customer acceptance before purchase. A rejected or expired revision creates no purchase. Lock the currency and final amount of an accepted quote and never charge later exchange-rate differences without fresh explicit consent. Once purchase evidence is recorded, ordinary cancellation stops and exceptions go to Support under the accepted quote terms. Damaged or mismatched global-shopping items are routed to Support with the order, purchase evidence and captured quote terms, with no automatic refund or deduction before review.
- The owner approved two-stage collection for assisted shopping. Finance publishes the initial percentage for new quotes, initially 80%. The first payment covers at least the quoted product, international shipping and duties. Customers may pay the full total immediately. Collect the remainder after hub receipt and before grouping for local distribution. The accepted quote retains its amounts when the policy changes. An unpaid or uncertain payment cannot authorize purchase or dispatch. Cancellation before a confirmed or unresolved purchase returns collected wallet funds once. After confirmed delivery, Finance may transfer the fully collected amount to platform clearing against the individual custody evidence. Supplier disbursement and exceptions require their own approved reconciliation terms.

### Vehicles and safety

For Store delivery, keep the Captain's vehicle ownership and approved basic eligibility checks. BTHWANI has no platform-owned fleet or centralized vehicle maintenance. Existing approved safety and optional reminder behavior remains scoped to its owner; do not expand vehicle detail in the delivery journey.

Vehicle inspection observations belong to the Captain and vehicle context recorded at submission. Show the original vehicle and report time in authorized Captain and Operator history. An observation does not certify roadworthiness, grant eligibility or automatically assign work. Document review, inspection, maintenance and dispatch eligibility are separate decisions. Preserve reports when vehicle details change.

When authorized maintenance or inspection evidence establishes that a vehicle is ineligible for safe operation, stop assigning that vehicle until the applicable return conditions are verified. Keep the Captain's account eligible when its independent requirements remain satisfied, and allow another approved vehicle where supported. Show the reason and the steps to restore eligibility. Preserve inspection and maintenance history and handle any active custody safely.

The Captain owns the vehicle. Offer a simple optional next-maintenance reminder in the Captain vehicle screen, with direct edit and clear actions. The reminder does not require Operator approval, create platform work orders or affect dispatch eligibility. A reminder date alone does not establish that a vehicle is unsafe.

### Discovery and clear commitments

Apply the existing owner decisions on discovery, pricing and addresses consistently across Customer journeys. Let customers find eligible Stores and products by Arabic names, alternatives and barcodes, with contextual filters. Show the Store responsible for each Offer, its sale unit, current price and eligible discount. Compare prices only on a clear unit basis. Show delivery method, applicable charges and the final total before commitment. Revalidate price, availability and coupon eligibility at confirmation.

Reuse authorized saved addresses and allow correction. Point-to-point item transport requires independently verified pickup and drop-off map pins and access details. Keep the item description separate. Preserve manual entry when location permission is declined. Restore uncertain checkout results through the original attempt before allowing another commitment.

The owner approved a location mismatch warning with permission and a choice to confirm or correct the intended address. Allow orders for another recipient and manual address entry. Support price and discount sorting and price-range filtering on eligible results. Compare compatible sale units on a clear basis and use verified reference prices for discounts. Show nutrition information when reliable data exists, including its measurement basis and estimated status where applicable.

The Customer home page supports operational announcements, image-based promotional banners and an all-offers destination. Content management controls ordering, publication, expiry, appropriate targeting and safe destinations. Provide managed categories with images and a full category view. Keep Store classification, product categories and Store sections distinct. Store cards show the real logo, name, address, order availability, service methods, rating, favorite action and eligible offers. Show distance when reliable location is available with appropriate consent. Display service availability by area and time according to approved rules, independently of Store opening hours and browsing availability. Product cards identify the seller in multi-Store results and show the image, sale unit, price and cart action. Do not show stock quantities or stock-status labels to Customers. Show verified discounts and comparable unit prices where supported. The [owner decision](BTHWANI-PRODUCT-AUDIT.ar.md#قرار-المالك-بشأن-الصفحة-الرئيسية-وبطاقات-الاكتشاف) records the approved scope and priorities.

Allow horizontal browsing of multiple announcements and promotional banners. Provide an independent image enlargement and close action. The banner body opens its approved Store or eligible campaign destination. The all-offers view lists promotional images and supports returning to the home page. Opening subscription details must never activate a subscription or charge the customer.

After explicit owner activation, provide one service picker in Customer for
Shopping and Delivery, Passenger Rides, Open Market and Bookable Offers.
Shopping and Delivery is the first-install default. Keep the last service
explicitly selected on that device and restore it on a later launch. A direct
link or notification opens its requested destination without changing the saved
preference. Preserve the cart, account, pending orders, rides, reservations and
support access across service changes. Show only activated services. Keep
«وصل لي», assisted global shopping and pickup reachable while their navigation
placement is resolved. The selector is navigation and discovery state. It does
not grant authorization or combine service transactions.

Reuse the existing design system, discovery shell, content tools, media,
categories, search and card patterns when their meaning fits. Each service keeps
its own authoritative facts and actions. Product purchase cards retain Store
Offer, price, sale unit and cart semantics. Personal listing cards use listing
price, location and contact. Bookable cards use availability, period and
reservation terms. Passenger rides keep their pickup, destination, fare and
safety journey. A shared card or banner presentation does not merge those
lifecycles. Content publication separates a banner's placement from its click
destination and filters eligible content by placement before pagination.

Customer discovery also supports short vertical videos (Reels). Customers swipe
up or down between videos and can open the associated eligible Store, Product
or Offer through its canonical Customer route. Keep playback controllable and
provide accessible navigation, a clear close action and recovery for unavailable
media or withdrawn destinations.

Authorized Operators can create, review and publish platform Reels centrally
from the Operator workspace, including Reels for eligible Stores, Products and
Offers. A Merchant submission is optional. Merchants may submit MP4 videos for
their own Stores with a title, description and optional cover image for Operator
review. Only approved and published videos appear to Customers. Content
publication does not change an Offer, price, availability or marketing consent.
The [owner decision](BTHWANI-PRODUCT-AUDIT.ar.md#قرار-المالك-بشأن-ريلز-الاكتشاف) records
the scope and reference limitations.

Enable complete local delivery subscription and prize-wheel journeys with clearly
labelled synthetic plans, funding, eligibility, renewal and cancellation. Verify
their effects on eligible local checkout and promotions through the existing
domain owners. Real activation, binding financial terms, providers and legal
conditions require explicit owner authorization. The [owner decision record](BTHWANI-PRODUCT-AUDIT.ar.md#مراجعة-توصيل-ون-وكيو) records the comparison and approval boundaries. Global assisted shopping already has an approved quote-and-acceptance journey.

Compare delivery plans using the same demand and cost assumptions: show
customer savings, contribution, maximum cost, eligible Stores, minimum order
value, duration and delivery limit. Outside the plan, show the ordinary fee.
Simulate renewal only with explicit consent and allow cancellation. A prize
study uses free, bounded participation, visible odds and a funded maximum award;
reject duplicate participation or an insufficient budget before drawing.
These values are examples, not approved prices, odds or commercial terms.

Operational readiness must identify actual blockers and link to authorized repair actions. Optional appearance tasks do not block ordering unless an approved rule requires them. Merchant and Operator workspaces show scoped totals and actionable exceptions with their source and freshness. Distinguish missing data from zero, sales from settled funds, and campaign association from causal lift. Provide an Operator unit-economics view separating commission, delivery fee, Captain cost, payment fees, variable support cost and platform-funded discounts per order, city and Store. Distinguish failed reads from empty or zero results across all four apps with a clear reason and retry action. Reset private drafts and editors whenever account or Store scope changes. Verify user effort (steps, errors and re-entry) across core journeys with full operation when AI is disabled. Show clear step-by-step onboarding blockers across Customer, Merchant and Captain apps, preserve draft state during poor connectivity without duplicate actions, discard stale async responses, distinguish estimates from confirmed values, enforce authorization and revisions server-side on every write, keep secrets and tokens out of logs and share links, require `44×44` touch targets with readable contrast and keyboard access, constrain optional AI assistants to authorized reads with explicit human confirmation for consequential actions, record attributable audit trails for sensitive Operator decisions, and close reference-led items only with integrated verification and cleanup evidence. See the [audit reconciliation](BTHWANI-PRODUCT-AUDIT.ar.md#مصالحة-تدقيق-المنافسين-والذكاء-الشامل) for decisions and owning work.

## End-to-end journeys and handoffs

The table connects the product journeys to their responsible domains. Each domain
owns its facts and writes under [canonical ownership](ARCHITECTURE.md#canonical-ownership).
Applications show the resulting state and the next authorized action. A handoff
never transfers the right to modify another domain's records. The detailed rules
in the surrounding sections and the [owner decisions](BTHWANI-PRODUCT-AUDIT.ar.md)
apply to each journey.

| Journey | Handoff and observable outcome | Failure or recovery |
| --- | --- | --- |
| Identity and roles | Identity admits the person and role, then the resource owner checks current Store, Captain or Operator access. | Revoke access at the owner, clear stale private views and offer authorized recovery. |
| Store setup | Merchants creates the Store, Geography validates its city and service area, Catalogue supplies Offers and Inventory supplies availability. The Merchant publishes or changes market visibility independently. | Keep the draft or current publication, explain missing requirements and recheck changes before publication. |
| Discovery | Discovery and Content surface eligible Stores and Offers from Merchants and Catalogue, using current geographic and operating facts. | Show unavailable or stale facts accurately and retain a manual search path. |
| Catalogue and stock | Catalogue identifies the variant and Store Offer. Inventory records receipts, locations and reservations before stock can be promised. | Review unmatched imports and discrepancies. Reconcile uncertain writes before retrying. |
| Checkout | Commerce coordinates checkout and captures confirmed Store Orders and terms. Inventory reserves stock, Promotions validates redemptions, and Finance records payment allocation. | Revalidate changed terms with the payer. Preserve successful Store Orders and reconcile or compensate only the affected obligations. |
| Preparation and delivery | Commerce advances the order, Fulfillment offers and assigns eligible Captains and records custody and proof, or the Customer collects the order. | Handle refusal, expiry, cancellation or failed delivery using the current custody and permissions. Prevent duplicate assignments. |
| Money and settlement | Finance records funding, collection, obligations, applicable handover, refunds and beneficiary settlement against original references. | Reconcile pending or unknown outcomes before retry or compensation. Show outstanding obligations and authorized review. |
| Passenger rides | Mobility owns booking, matching, fare decisions and trip completion. Fulfillment supplies eligible vehicle and Captain facts, and Finance owns financial effects. | Recheck eligibility and explain fare changes, cancellation or recovery in the ride context. |
| وصل لي | Logistics captures the accepted quote and policy, assigns the eligible Captain and records delivery evidence. | Preserve the accepted version and custody. Route failed delivery and eligible returns through the original request. |
| Global shopping | Shopping records the reviewed quote, Customer acceptance, purchase evidence and Operator-selected local distribution assignments. Finance owns payments and settlement. | Explain changed quotes before purchase and preserve independent custody and recovery for each order. |
| Communication and support | Commerce owns Store inquiries and order conversations, Notifications delivers scoped messages, and Support records cases and decisions. | Respect current access and consent. A complaint does not authorize a financial or custody change. |
| Policy and administration | Operator exposes the responsible domain's policy, scope, version and effective time. The owning domain checks the current grant before applying the change. | Deny unauthorized changes, preserve historical commitments and show the reason and current effective rule. |
| Content and appearance | Content and Appearance own their respective drafts, review, publication and restoration. Catalogue and Merchants retain their own media and Store facts. | Preserve the published version on failed review or publication. Keep previews isolated from live writes. |
| Developer integrations | Developer owns scoped credentials and delivery diagnostics. Domain owners produce authorized events and enforce their own writes. | Respect revocation, retain event identity and reconcile retries without duplicate effects. |
| System observability | Authorized Operators inspect system health, API latency and errors, database pressure and background processing over a selected period. Platform runtime owns diagnostic signals. | Show stale or unavailable measurements explicitly. Allow scoped drill-down without exposing customer data, secrets or raw SQL. |

### System observability

Provide a read-only system health workspace in Operator for authorized technical
roles. Show request volume, failures and latency, database connection pressure
and slow query aggregates, background work and dependency health. Let the
Operator move from an affected time window to evidence of likely bottlenecks.
Distinguish observed facts from hypotheses and show when collection is stale
or unavailable. Integration credential and webhook management remains a separate
journey. See [system observability ownership](ARCHITECTURE.md#system-observability)
and the delivery work in [#112](https://github.com/riqobth/bthwani/issues/112).
The workspace does not authorize production access or external telemetry export.

Apply the [acceptance policy](DEVELOPMENT.md#work-and-acceptance) to the actual
affected applications and contracts. Local synthetic scenarios may exercise
each outcome without activating external services or using real funds.

## Identity, finance and transactional integrity

After a confirmed delivery, a Customer may voluntarily tip the delivering
Captain from the Customer's BTHWANI balance. Do not preselect an amount or
require a tip. Record the authorized transfer through the shared Finance
ledger, prevent duplicate payment, and show the confirmed result. Real
financial terms and activation remain subject to approval.
After a confirmed passenger ride, the Customer may also voluntarily tip the
ride Captain from the BTHWANI balance. Use the same Finance transfer and
duplicate-payment safeguards as delivery tips, with no preselected amount.
Refunding a Store Order does not automatically refund a separately paid
Captain tip; review tip errors through Support and Finance.

Gift credit is usable at all eligible BTHWANI Stores. Issue and redeem it
through the shared Finance ledger. When cancellation is eligible and the gift
is entirely unused, return the amount to the original payer through the
approved refund process. Check the current redemption state before refunding
and prevent duplicate credit or refund.
Direct cash-out of gifted credit is outside the initial scope.
Ordinary gift cancellation applies only while the gift is unused. Route
partially used gifts to Support and Finance for exceptional review, preserving
applicable rights and the amount already redeemed.

For a cash collection, the collector may return change in cash. Record the net
cash retained and refer any unresolved difference to Support and Finance. Do
not automatically credit a digital change amount or treat the difference as a tip.

Do not automatically expire purchased gift credit in the initial scope.
Any future expiry terms require separate approval and disclosure before purchase.

Provide a printable invoice using the authoritative issued invoice data, Store
name and logo where permitted. Keep required financial fields and corrections
under Finance ownership. Keep issued invoices immutable and correct errors
with a linked credit or adjustment note or a linked corrected invoice. Preserve
the customer and recipient snapshot captured at confirmation on past orders and
receipts even if the profile name later changes. Let Customers view, print or securely share saved receipts via device actions without requiring mandatory email delivery in the initial scope. Simple presentation settings suffice; a general
template designer is outside the approved scope.

Use the standard invoice for now. Dedicated company-buyer invoice details
and workflows are deferred until a concrete need and applicable requirements
are established. Legally required invoice fields remain mandatory.

- If a Customer refund becomes due after the Merchant payout, Finance records and reviews the resulting amount owed under the captured agreement. Recover it from future earnings only where the agreement authorizes that treatment. When a Merchant cancels renewal, paid subscription benefits normally continue through the paid period, subject to the accepted plan terms.

- Evaluate a platform coupon's minimum purchase separately for each Store Order in a multi-Store checkout. Apply the configured usage and funding limits to each eligible redemption. Restore consumed promotion budget only when an eligible cancellation and its financial reversal are confirmed, once against the original funding shares.
- For a partial return after a threshold discount, use the captured return terms. Recalculate the refund only if the Customer accepted explicit return conditions at purchase. Otherwise preserve the original discount on the remaining items. Never automatically charge a new amount.

- Allow mixed wallet and cash payment for either BTHWANI or Store-affiliated delivery when the collector is authorized and settlement can be verified. Preserve the collector and funding obligations separately. Customer Pickup is outside this mixed-delivery decision.

- Count a legitimately delivered order with verified payment toward the three-order qualification even if it is later fully refunded for a reason outside the Customer's responsibility. Exclude fraudulent or cancelled orders.

- Mixed payment combines internal BTHWANI credit and cash on delivery for the same order. Record the payer's allocation separately from beneficiaries and fee funding. Show the customer's total and charges before confirmation. Revalidate coupons at confirmation, explain any changed total and obtain acceptance. Restore eligible coupon usage on cancellation without double restoration. Partial refunds follow affected items and actual payment shares, including allocating refunds proportionally back to original gift-credit and cash or wallet sources.
  When an affected item's payment shares were not recorded, use the original
  amounts actually collected from each source proportionally. Apply this
  only when the result is exact in currency units and does not exceed each
  source's remaining refundable amount. Refer an inexact or ambiguous
  allocation for authorized Finance review before posting any refund.

The BTHWANI internal balance is a liability ledger, not a licensed external wallet. Eligible Customers, Captains, Merchants and future FieldMarketers use official payment providers for Cash In and Cash Out. The same provider wallet normally supports both where contracted. BTHWANI selects providers and verifies wallet ownership on onboarding. Changing an approved wallet requires a request and verification by authorized staff, with an audit record. No self-service replacement.

Credit the confirmed full top-up amount to the user. Provider fees normally belong to BTHWANI and vary by provider under the approved agreement. Account for and reconcile fees separately, including when deducted from provider proceeds. Settlement may be daily, weekly or requested by the beneficiary. A schedule creates a review opportunity and never authorizes automatic external payout. Finance staff approve eligible payouts and resolve pending or failed transfers against the original reference. A Captain's confirmed unspent earnings may contribute to COD coverage after existing obligations and reservations, excluding amounts pending or reserved for payout. Platform Captains replenish their internal balance through their official wallet without a cash handover to BTHWANI.

Cash collection, custody handover where applicable, and beneficiary settlement are distinct outcomes. Platform Captains retain collected cash and replenish their internal balance through their verified official wallet. Do not require a cash handover to BTHWANI for this model. Show each confirmed state and its original reference to the authorized actor. A handover where applicable does not establish Merchant earnings or platform commission. Where settlement is unavailable, show the outstanding obligation and the authorized recovery path. Preserve the terms captured for the order.

- One stable person identity across contacts and independently admitted roles; Store/organization scope, employment, Captain standing and financial entitlement are distinct. Current resource owner checks authorization, revocation and readback; protect session/refresh, recovery, cross-origin handoff, account switching, storage and privacy. Prefer qualified standards and Passkeys/WebAuthn for privileged access; separate bootstrap, enrollment, authentication, recovery and grants. Do not import old identities, keys or credentials. Recipient is not purchaser or payer by default.
- Use a single qualified ledger and authoritative product domains to achieve exact, attributable, balanced financial effects. Explicit currency/atomic units (including YER), range, rounding only by approved policy, immutable postings, linked reversals and reconstructible balances. Distinguish available/held/posted balance, cash custody, liabilities, receivables, earnings, funding, settlement and payout; no writable shadow balance. Versioned currency/terms changes retain historical meaning. Actual financial authority, independent review, activation and legal admission are distinct.
- Support accounting period locking (no modification of closed-period postings;
  adjust in the open period), daily provider reconciliation reporting to flag
  discrepancies without automatic balance adjustments, and separation of
  subscription entitlement from billing status during the disclosed grace
  period.
- Show fare estimate basis clearly before selecting a passenger ride offer,
  and route Captain appeals of ratings or decisions through the shared Support
  appeal process preserving the original decision.
- Consolidate all settings at their owning domain without duplicate consoles.
  The product decision audit concludes at 300 approved decisions; subsequent
  updates arise only from verified gaps discovered during live execution.
- Versioned Store commercial agreements: commission or subscription as supported/approved, exact bases, fees, collector, mode, currency, effective dates, consent and Finance review separate from activation. Preserve historical terms and open rights. Use configurable example rates locally. Actual rates and changes require an approved agreement. Subscription is an entitlement to supported contracted services, not identity/publication/payment authority. Keep payment allocation (wallet, cash, eligible mixed/other tender) distinct from beneficiary allocation; no duplicate credit for Store-retained proceeds. Explicit commission receivable/remittance and reconciliation where applicable.
- Bookable Offers and Reservations use the same commercial agreement models and administration as Stores, with one active model per agreement, commission, subscription or explicit exemption. The agreement identifies the covered activity. The current no-payment reservation request and confirmation create no fee or financial posting. Commercial activation, rates, commission basis and financial settlement require approved terms and Finance ownership.
- Each Store has one active commercial model under the current decision, commission, subscription or explicit exemption. A hybrid requires a separate commercial decision. Distinguish permanent free access, a time-limited trial and zero commission. Show subscription services, limits, duration, renewal, cancellation, grace period and expiry effects. A paid transition requires explicit acceptance of the new terms.
- Captain COD coverage is different from cash actually collected: verify eligible available coverage net of existing holds; atomically reserve the required cash exposure with assignment or reconcile the exact operation on unknown outcome. Store-affiliated Captains may receive cash orders under their Store's agreement without requiring BTHWANI COD coverage unless that agreement explicitly requires it. Retain custody, handover, shortage/overage and obligations until verified release/settlement. Learn from reference Ledger/FleetOps cash functionality and implement required behavior without double booking. Distinguish platform and Store-affiliated Captain proceeds and rights.
- Customer and Captain funding, refunds, earnings, beneficiary settlement and authorized exceptional withdrawal require verified provider/owner evidence, exact original references, attributable review and reconciliation. Never treat payment initiation, provider timeout, mock, screenshot or missing acknowledgement as final success or failure. An identical operation cannot duplicate effects; conflicting final intent under the same operation identity fails. A mutable draft/hold identity can have explicit versioned commands, not overwritten committed history. Unknown cross-owner effects reconcile before retry, release, compensation or payout. Verify actual concurrency, interruption, restart and durable readback; compensation is a new authorized effect. No actual money, protected commercial terms, provider activation or spending without owner approval.

### Account security and sessions

- A verified phone number identifies one person account with independently admitted roles. Show the linked roles when the person requests closure and let them explicitly choose to end a role or close the whole account. Preserve access needed for active obligations and eligible balance settlement, and have authorized staff resolve unsettled balances before closing those obligations. Changing the verified phone number requires verifying both the old and new numbers, with Support recovery when access to the old number is lost.

- When a Customer requests account closure with active orders, keep the request pending and provide limited access to those orders until their obligations are resolved. Complete closure under the applicable retention rules and preserve required financial records. Provide a scoped personal-data export request through Privacy and Support after identity verification, redacting other parties' private data.
- When updated terms or privacy policies are published, show a clear summary of changes and require explicit consent for affected actions while preserving read access and active orders.

A signed-in person can reach account security in each role application,
including before role admission completes. Password changes use the identity provider's settings
flow, require matching confirmation and clear the inputs after submission.
Explain reauthentication or an uncertain outcome without replaying the
password. Never store or log password values.

A signed-in person can review their own active sessions with authentication
and expiry times, without tokens or network addresses. Use bounded pages and
refresh. Send an immediate security alert with time, session type and a link
to manage sessions whenever a sign-in occurs from an unrecognized device. Ending a selected session or all other sessions requires confirmation
and preserves the current session. Cancellation has no effect. Refresh the
list after revocation. Recheck the bound account before writing, reject
foreign or invalid session identifiers, and show a recovery path for an
uncertain result.

Merchant and Captain may opt into a local privacy lock on supported native
devices from account security. Lock private screens on return from background
and on a fresh app launch until the operating system confirms device
authentication. Allow the device credential when supported and ordinary
sign-in as recovery. Keep active mission tracking running while the screen is
locked. The setting belongs to the device and application. Do not add a custom
PIN or paid provider. Web and unsupported devices retain the normal session
flow. Server authorization, session expiry and revocation remain authoritative
for every operation.

Customers may opt into device verification when confirming an order on
supported native devices. From account security, the setting applies to order
confirmation, payment of an existing order and acceptance of a quoted fare.
Prompt at the point of commitment. Browsing and submitting a request for a
quote remain available. Stop the write if verification fails or the app goes
into the background. Web retains the existing session flow. Device verification
is local and never replaces server authorization or financial controls.

### Order history, receipts and Store activity

Customers can open their orders directly from discovery and return to their
drafts and selected history context. History is scoped to the signed-in person.
Support all, active and past views, stable bounded pages, and search across
owned order and Store numbers and purchased item names. Accept Arabic and
Persian digits and normalize Arabic search forms. Keep failed reads distinct
from empty results, discard stale responses, and clear private context on
account change. An individual receipt remains available independently of the
history page, wallet or address reads. Unknown and foreign orders reveal no
private details. Opening a receipt never submits an order or payment. Show
authorized conversations and eligible live delivery tracking from the receipt.

Store owners and authorized staff can browse their Store's all, active and past
orders in stable bounded pages, with follow-up actions limited by current
permissions and state. Preserve completed-order review and return access.
Merchant overview counts cover all orders created in the selected rolling
period, independently of the visible page. Counts describe current order
statuses and do not establish settlement or conversion. The authorized
performance view defines its periods, currencies and merchandise totals
explicitly and clears stale results when access or reads fail.

## Role navigation and focused tasks

Group secondary navigation by task while keeping primary destinations and the
current task visible. Closing a navigation sheet leaves the task unchanged.
Customer discovery links to independent services without duplicate account
links. Account navigation includes personal actions and favorites, with orders
and saved carts adjacent. Keep invoice totals and confirmation accessible
while scrolling, subject to checkout validation. Prioritize Captain tasks,
Merchant order attention and intake warnings, and compact Operator navigation.
Keep secondary details available on demand, with permission checks and
accessible controls on narrow and wide screens.

Keep the Customer workspace mounted across canonical Store navigation and
browser return, using the available viewport for scrolling without reserving
space for the router. A direct Store link remains usable. Basket review opens
the receipt for each recorded order without submitting checkout or payment.

Place Merchant Store work before account security. Personal appearance opens
from the account menu in a dismissible dialog that stays open during a save
and closes on logout. Store settings keep their selected destination visible
across the six destinations. Use compact rows where readable, a single column
at large text scales and a wrapping layout on wide screens.

Operator sections have a clear heading and purpose, including empty queues.
Keep grouped destinations, search results and selection accessible in the
sidebar and narrow-screen drawer. At 320 CSS pixels, dashboard metric shortcuts
use a consistent two-column layout and the shared minimum touch height without
changing their destination. Normalize Arabic and Persian digits in Store
search. Carry an exact authorized Store ID separately from editable search
text, distinguish equal names by ID and allow a widened search to return to
the selected Store.

### Workspace state and financial display

Keep the authenticated account controls available while a Store loads or
changes. Restore an unsaved Store draft only for the same authorized account
and unchanged draft revision. If the revision changed, show the current draft.
Submitted Store details remain read-only where required. Preserve unsaved
fulfillment choices when moving between settings sections.

After an uncertain stock rejection or failed catalogue refresh, hide stale
stock and read the exact Offer again before offering another action. On Store
or account change, clear prior staff data immediately. A denied refresh keeps
staff changes unavailable until access is verified. Logout must revoke the
session, and other open workspaces must hide prior private data on revalidation.
Embedded previews remain isolated from the authenticated workspace.

Display money in major units with its currency code. Keep amounts exact in
minor units in contracts and calculations. If currency precision is unknown,
label the value as minor units. Do not guess a decimal scale.

### Conversations, notifications and support

Merchants may use authorized customer segments and aggregate reports under
the existing consent rules. Do not offer bulk exports of customer names or
phone numbers. Order participants retain only the scoped information needed
to fulfill or support a specific order.

- An authorized Merchant may grant a support worker temporary read-only access to specified Store information for a support case. Show scope and expiry, allow revocation and record access.

Provide one conversation capability and a Merchant inbox. Reuse message mechanisms where semantics match while retaining Commerce, Support and Notifications ownership. See the [communication and intelligence specification](COMMUNICATION-INTELLIGENCE-SPEC.ar.md) for coordinated acceptance. Customers can open a Store conversation from the Store or a product, with the product attached as context. Order conversations retain their order-specific participants and permissions, including any authorized delivery participant. The inbox shows context and routes to the correct conversation without exposing private Store inquiries to delivery participants. External WhatsApp inbox integration remains optional for later qualification. Authorized participants can exchange text, images, recorded audio, recorded video and documents in the conversation. Apply attachment limits and access checks, and provide clear upload and failure states. Live video and voice calls between participants are outside the initial scope.

Provide a lost-item support entry from passenger trip history. Route it through
the existing support process with the trip reference and protect personal
contact details from unnecessary disclosure.

A Customer may open a warranty request for an eligible purchased item from
its receipt. Use the existing support case and published Store warranty terms
to route and track it. A request alone does not authorize a refund or
replacement.

- Allow a Customer to report another problem on the same order. Attach related information to the existing case and allow a separate case for a distinct problem. Coordinate remedies to prevent duplicate compensation.


- Permit a reasoned appeal of a resolved complaint within the policy window even without new evidence. Preserve the original decision and route the appeal for authorized review. An appeal alone never triggers compensation or a financial posting.

- Merchants and Captains who experience repeated abuse from a Customer report it with evidence to authorized Support for protective restrictions or matching blocks. Do not provide unilateral permanent blocking.

- Apply default quiet hours in `Asia/Aden` time to marketing notifications only, deferring them until morning. Keep operational, order and safety alerts immediate.
- When a Customer opens an expired promotional notification, clearly state that the offer has ended and link to the current Store or active offers without adding the expired price to the basket.

An ordering Customer and currently authorized Merchant can exchange order
messages while the order is pending, accepted or ready, and read permitted
history after closure. Keep access to contact details, location, money and
custody separate. Each role has its own read position. Opening or paging
a conversation does not mark it read. Explicitly acknowledge only through the
displayed message so concurrent arrivals remain unread. Notification history exposes scoped identifiers, time and read state and
opens the authorized conversation without changing the read position.

Keep drafts and uncertain sends in the current verified session, scoped to
person, Store and order. Retry with the original message identity and text.
Clear private views on backgrounding, denial, logout or account change, and
reauthorize before restoring a draft. After a full restart, inspect history
before sending again. Failed reads remain distinct from empty results.

A Customer can open an order support case from the receipt or marketplace,
reply and revisit public explanations and notifications. Show the authorized
order context before creation. An active Operator can reply, resolve with a
public explanation, and record private investigation notes or an attributable
internal escalation. Notes and escalation reasons never appear in Customer
messages or notifications. Resolved cases are read-only and retain their
history, private notes and escalation record. A matching resolution retry
returns the recorded result and a conflicting one fails. A case never changes an order, payment or custody obligation.

Order case queues by latest activity. Operators can filter all, open,
resolved and actively escalated cases, with open cases shown by default.
Apply filters before bounded cursor paging. Customer support notification
history includes read and unread entries, at most 50 per page. Acknowledge
individual entries idempotently after opening the authorized case. Newer
navigation or a pending write must prevent a delayed notification from
switching the selected case or acknowledging an obsolete view. Preserve
the original request identity for an explicit retry after an uncertain write.

## Ease of completing tasks

Across Customer, Merchant, Captain and Operator, prioritize the simplest safe path to the user's intended outcome. Reuse authorized context and saved preferences, prefill reliable values, present the next relevant action and avoid repeated entry or navigation. Let users inspect and correct suggestions and understand missing or uncertain information. Support keyboard, screen reader, Arabic/RTL and touch use. Preserve explicit confirmation for consequential changes to money, rights, privacy or commitments. Judge success by task completion, effort and errors as well as interaction count, including recovery paths.
Design and verify each affected journey end to end, from entry and orientation through decisions, actions, completion, handoffs and recovery. Keep the next step clear, preserve context across authorized transitions and make progress, waiting, failure and return paths understandable. Reduce unnecessary steps while preserving consent, safety, user control and required confirmations.

## Operations, experience and intelligent features

- Customers may share an invitation link. Eligible rewards use the shared loyalty capability under approved funding and terms. Merchants can select authorized customer segments for campaigns subject to marketing consent. Store promotional popups are optional, dismissible and frequency limited.

Customers and Merchants can share published links through their applications.
Ordinary sharing does not create a commission. Use the existing invitation and
loyalty capabilities for eligible rewards. Defer a separate sale-commission
affiliate program. The future FieldMarketer role remains independently deferred.
Measure campaigns within BTHWANI using scoped data. External advertising trackers
require separate privacy and integration qualification and are off by default.
Manage approved integrations through Operator developer administration. Keep
the experience focused on granting scoped access, viewing delivery status and
revoking or replacing credentials. Use the existing domain APIs and event
delivery capabilities. Verify one complete synthetic consumer journey,
including denied access, credential lifecycle, signed webhook delivery,
bounded retries and recovery without duplicate effects. External access and
production activation require separate authorization. A separate Merchant
app marketplace or public developer portal is outside the initial scope.

Customers may opt in to alerts for new offers from a specific Store. Use the
shared notification preferences, respect frequency limits and allow immediate
opt-out. Treat these alerts as marketing.

Paid Store placement is deferred. Continue ordinary discovery and eligible
promotions. Revisit paid visibility only after reliable traffic measurement and
separate commercial approval. Any future paid placement must be labeled.

Merchants can search authorized pages, products and orders in the active Store. A role-scoped assistant can use the same sources to answer questions and prepare drafts for review. Publishing or changing business data requires the authorized Merchant's confirmation. Direct image upload remains available. Social-account image import is deferred for evaluation when it offers measurable value. In passenger rides, support one intermediate stop selected before confirmation, with the fare shown to the passenger.

Every admitted end-to-end task across Customer, Merchant, Captain and Operator
must use available authorized context to reduce user effort. The backend must
supply validated context, relevant defaults, ranked options and actionable
signals where the facts support them. Applications must surface the next
permitted action and the reason for a recommendation or blocker within the task.
Dashboards must prioritize exceptions that need attention and provide direct
access to the affected work. Eliminate avoidable searching, filtering,
cross-referencing and repeated entry of information the platform already has.
Make routine tasks easy, intelligent and pleasant to complete. Use the fewest
necessary taps, clicks, keystrokes and page transitions to reach the user's
intended outcome. Prefer contextual defaults, direct actions and progressive
disclosure of advanced options. Avoid redundant prompts and repeated entry.
Keep navigation predictable and feedback clear, responsive and accessible.
Keep recovery available when a task is interrupted.
Where evidence is missing or stale, show the limitation and a usable manual path.
Preserve meaningful consent and confirmation for changes to money, rights,
privacy or commitments.

Customer, Merchant and Captain applications must each deliver this experience
throughout their own journeys on supported targets. Operator Web must meet the
same standard for its workspaces. Customer discovery, comparison and checkout,
Merchant catalog, inventory and order preparation, and Captain assignment,
pickup and delivery must expose relevant context and the next safe action within
the task. Captain guidance must minimize distraction while driving. Operator
priorities and direct actions must cover authorized operational workspaces.
These examples do not limit the requirement to the listed tasks. Staffing
levels do not define product acceptance or restrict the requirement to Operator.

This requirement applies to ordinary screens and workflows as well as dashboards.
A chatbot, visual redesign or model integration alone cannot satisfy it. Judge
the outcome by successful task completion, avoidable effort, accuracy and
recovery in the actual journey. Apply the requirement to existing journeys when
reviewing or changing them. Record wider gaps as unaccepted until verified.

The owner requires core operational intelligence for every admitted journey
across Customer, Merchant, Captain and Operator. Ordinary end-to-end work must
remain usable with all AI providers and assistants disabled, unconfigured or
unavailable. Use domain facts and explicit rules to guide the next step, explain
blockers, reuse authorized context and recover interrupted work. Do not require
users to prompt an assistant to discover or complete ordinary tasks.

Design Merchant and Operator workspaces so one authorized person can discover
and complete the routine work within their granted responsibilities. Surface
pending work, reasons, permitted actions and links to specialized work with
context preserved. Staffing assumptions never grant additional permissions or
waive required approvals, financial controls, custody or privacy safeguards.
Automate routine steps only where the owning domain permits them. Show the
result and recovery path. Apply the same guidance principle to the other roles
in a form appropriate to their tasks and safety.

- Bounded company and Store employee administration: employment history, jobs/departments, optional attendance, documents, scoped Store access and Captain affiliation where needed; employment alone grants no Operator, financial or dispatch authority. No speculative general payroll/ERP replacement. Support admitted workforce, fleet and warehouse capabilities.
- Operational bells notify the relevant parties at the appropriate stage of an order. At verified arrival, notify the customer according to address preferences and show a countdown to the Captain and authorized staff. Remind within configured limits, then alert operations to contact the customer through the platform if there is no response. Timer expiry alone does not cancel or charge. Platform Captains do not receive the customer's personal phone number. Opportunity maps show aggregated store areas or broad approximate passenger demand without identifying homes.
- Three completed successful orders with verified payment results qualify a customer for ordinary repeat ordering without routine extra verification. Before qualification, use lightweight risk-based confirmation. Unusual orders can still require review with a clear reason and appeal, especially cash and nonreturnable goods. Do not penalize customers for cancellations outside their responsibility.
- Order-scoped private conversation, attachments/media, transactional notifications, delivery/read status and scoped support/exception work. Adopt suitable chat/support mechanisms and enforce current product authorization. Use the approved three-order qualification and risk-based exceptions for early-order confirmation. Avoid blanket human contact and parallel support engines. Preserve notes, claims, evidence, resolutions, privacy and escalation without changing money/custody outside its owner.
- Store and platform content, banners/carousels, approved short-form media, categories, promotion and canonical links: controlled draft/review/publication/expiry/takedown, rights, eligible audience/Store scope and safe media. Store direct presentation and marketplace/homepage visibility obey the same underlying publication owner. Support admitted review/vote, promotion and campaign functionality; qualify discounts, eligibility, usage limits, funding shares (merchant/platform/shared), atomic budget/quantity limits, redemption/reversal and order economics. No unapproved stacking or fabricated fallback content.
- One coherent Arabic/RTL-first design identity and a premium, contemporary, expressive, intelligent and comfortable end-to-end experience across all four applications. Visual craft, coherent journeys, purposeful motion, micro-interactions and useful feedback are product quality, not optional polish. Select colors, visual styles and interaction techniques by actual value, without a fixed single-color rule or unqualified palette. Preserve role-appropriate clarity and Captain safety. The experience includes semantic tokens, accessibility, native/web primitives, system/light/dark, legible local numbers/units/currency/addresses, clear actor jobs, responsive views and honest loading/empty/error/denied/offline/retry states. Use consistent terminology, navigation, inputs, focus, keyboard access and error/status semantics; target WCAG 2.2 AA for applicable Web surfaces and corresponding native accessibility requirements. Verify with suitable automated and manual interactions including assistive technology where applicable. Nonfunctional placeholders or mock success do not constitute accepted journeys. Avoid duplicated UI kits, navigation, policies or theme authorities. Apply the [BTHWANI design system](ARCHITECTURE.md#design-system) before expanding interfaces; reuse qualified patterns and validate the actual experience continuously. Use an appropriate design/editor surface within Merchant and Operator (templates, preview, review, publish and rollback) at the same Store content owner, not another storefront/publishing system. Policies and design have distinct permissions and semantics; group navigation by real tasks. Verify rendered device/browser behavior, not just mock screens; preserve recoverable input and prevent stale private responses.
- Build owner-backed analytics: real completed orders/sales, conversion with defined denominators, retention where data supports it, coverage, unmet demand, timing, availability, campaign results, contribution, cash/fees/receivables/settlement and reconciliation. Distinguish zero, unknown, incomplete and stale; parent intent versus Store Orders; relevant period/timezone (Aden), authorization and privacy. Avoid new warehouse or analytics engine without proven need.
- Make every admitted full-stack journey intelligent at its domain owner. Customer, Merchant, Captain and Operator should receive relevant defaults, validated context, useful suggestions and automatic readback wherever reliable authorized facts exist. Minimize repeated manual entry and explain uncertain or missing information. Ask for confirmation when an action changes rights, money, commitments or sensitive data. Measure task completion and avoided entry against real journeys; intelligence coverage is a product goal, not a claim of perfect prediction or permission for autonomous writes.

The merchant sees preparation data. Delivery address and recipient details are disclosed only when necessary to the assigned delivery party and authorized Store staff. Access ends when the task no longer requires it. A Store does not automatically receive a marketing list. Separate service communication from marketing consent and preserve complaint, evidence and access history under applicable retention rules. Merchant reports cover their own Stores, while platform reports follow Operator grants.

Operator marketing groups campaigns, visibility and results. Merchants share published Store links and QR codes. Customers can share Stores and products without sharing cart or personal data. Keep sharing voluntary, merchant-funded discounts subject to consent, and marketing messages independent. Use scoped demand and fulfillment evidence for growth suggestions without automatic spending.

## Optional assistance and operational controls

Use one reusable conversational integration for Customer, Merchant and Operator, with isolated sessions and permissions. The server derives the active role, Store and grants from the authenticated session and retrieves only task-relevant authorized facts. Users should not need to repeat available context. The owning domains validate every tool action and return current results. A single model is preferred when measured task quality and cost support it.

Customer discovery and budgeted baskets, Merchant catalogue matching and stock reporting, and Operator factual analysis are candidates for role-scoped conversational assistance when admitted and enabled. Captain receives direct task guidance without a conversational assistant. Native search, validation, recommendations and operational explanations remain usable without a model. Assistance must show authoritative results, distinguish suggestions from committed actions, and preserve a manual path. Progress reflects real tool events. Allow cancellation without implying reversal of an already committed action.

Keep the same assistant session available across authorized pages within the active account, role and Store. Show answers, cards and drafts in chat by default. Open the existing page when requested or when a specialized editor is needed. Offer a compact in-page panel and a full conversation view suited to screen size. The user can close the panel and resume the task. Do not navigate for ordinary questions. Use the current selected resource for phrases such as “this order”, and ask when it is ambiguous. Preserve unsaved edits and prevent stale private results after scope changes. Confirm consequential actions through the same owner operation used by the page, with visible outcomes and safe recovery.

The optional assistant supports text and image input and user-initiated microphone input with spoken replies and visible text. Show the recording state, allow stopping or interrupting playback, and let the user review uncertain transcriptions before consequential actions. Deliver responses progressively where useful and measured. Continuous full-duplex voice, background listening and live camera streaming are outside the initial scope. Qualify speech quality, latency and cost before enabling voice.

For admitted media or voice, request purpose-specific permission and provide visible recording state and an immediate stop. Background listening is off by default and requires separate justification and approval. Match extracted information to current authorized records, expose uncertainty and require review. Images cannot prove product authenticity, food safety or payment.

Evaluate Arabic dialects, OCR, voice, forecasting and authorized channels only where they improve real tasks. Core build, startup, operation and recovery work without a model, key or budget. Models cannot authorize price, money, identity, publication or security changes. Optional paid capabilities require separately authorized availability and spending limits. Show why a capability is unavailable and keep the ordinary workflow available. Development, verification, deployment, enablement and spending approval are distinct. No paid provider, automatic fallback, or budget increase is authorized by this product direction. Operational work should identify the affected resource, cause and freshness, the permitted next action, its result and recovery path.

Treat persistent assistant memory and external channels such as WhatsApp as optional capabilities for separate qualification. Explain what context is retained, let the user opt in, review, correct and remove it under approved retention rules, and keep sessions and roles isolated. Channel linking requires verified identity and consent. Respect opt-out and distinguish delivery from receipt. Continue the native journey when a channel is unavailable. No provider or channel activation is implied.

For a paid intelligence study, compare a proposed request limit and fee against
maximum provider cost and contribution before other expenses. Reserve the
bounded cost once per request, retain an unknown result for reconciliation and
stop new requests on an overrun or emergency stop. The ordinary workflow
remains available. Study classifieds as drafts, moderation, publication,
inquiry and expiry with abuse reporting and contact privacy; no checkout or
promotion is implied. These studies do not authorize billing or publication.

## Cross-cutting product constraints

Design for intermittent and slow connectivity and modest devices: bounded payloads, progressive rendering, meaningful offline states, safe resumption of interrupted requests and secure recoverable drafts where justified. Distinguish locally queued from committed effects; never imply offline financial or stock commitment without authoritative confirmation. Verify representative devices, connection loss and constrained networks; quantify latency, resources and availability targets per admitted journey rather than invent global numbers. Define purpose, minimum data, retention, authorized export/deletion and recovery subject to legal and financial obligations, and access/revocation across devices. Do not destroy committed financial history on account deletion. Actual retention, commercial thresholds and data-use policies remain owner decisions; see [SECURITY](../SECURITY.md).

## Unified editing and simulation

Provide a single editing and simulation experience, accessible from relevant
Operator and Merchant workspaces. Open the complete affected application with
its normal navigation and the selected Store or context. Show editing tools
for the selected element or policy according to the actor's permissions.
Merchants may edit their authorized Store settings and permitted personal
appearance. Platform policy authority remains with authorized Operators.

Allow users to try appearance changes and proposed policies before approval,
compare current and proposed outcomes, and explicitly save or submit changes
through the owning workflow. Trials must not place real orders, move money,
change stock or send real notifications. Indicate which scenarios are supported
and which results depend on changing or unavailable data.

Deliver this capability when the affected application journeys, appearance
publication and policy rules have verified owners and contracts. Begin with
one complete Store appearance and policy scenario once those prerequisites
are met. Extend to other domains as their rules and safe evaluation become
available. Continue existing Store editing and policy work meanwhile.
See the [owner decision](BTHWANI-PRODUCT-AUDIT.ar.md#unified-editing-and-simulation)
and [architecture boundaries](ARCHITECTURE.md#unified-editing-and-simulation).

## Deferred scope and continuous evolution

- **FieldMarketer (deferred until the product is stable and the owner authorizes activation):** a separate role-focused smartphone experience for independent field marketers, without compulsory hours or salary under the intended model (subject to legal approval). Recruit merchants, vehicle owners and taxi drivers through referral links, codes, QR and approved onboarding offers. Region/campaign-specific rewards may accrue in stages on verified activation, real eligible sales or trips and continued activity. Provide transparent referral attribution, entitlement, balance and payout-request views; reject duplicate, self-dealing, collusive, fictitious or otherwise ineligible activity. No recruitment-chain or pyramid rewards. Keep pending eligibility distinct from financial entitlement and settlement; use verified owning operational events and existing financial authority, not FieldMarketer assertions. Reward rates, eligibility thresholds, legal terms and actual payouts require owner approval. Evaluate existing promotion, invitation and ledger capabilities and suitable external referral/attribution/fraud/offline components before building new ones.

Do not scaffold FieldMarketer apps or FieldMarketer referral, reward and payout infrastructure now. Keep its existing product requirements and research for post-stability prioritization. Ordinary promotion, invitation and finance functionality is evaluated independently of the deferred FieldMarketer application.

- **Open Market (owner-authorized for implementation in issue #107):** a lightweight personal classifieds experience within Customer, with Catalog-category discovery, city and price filters, reviewed publication, expiry, withdrawal, reporting and direct external contact. Sellers choose phone, SMS and/or WhatsApp. The matching external app opens with the seller's number when a buyer taps the method on an active approved listing detail. No in-app conversation inbox, checkout, item payment, delivery, bidding or paid promotion is included. Reuse compatible category identity, media and discovery presentation without making a personal ad a Store Product, SKU, stock position or Commerce Order. Public/commercial activation and any paid placement still require separate policy, compliance and Finance decisions.
- **Bookable Offers and Reservations (owner-authorized for implementation in issue #108):** one reusable Customer reservation journey and activity-aware tools in the existing Merchant app. Reuse compatible Store, category, media, discovery and design components while `reservations` owns offer terms, availability, capacity and the reservation lifecycle. The Customer sends a no-payment request and the Merchant confirms or declines it. No deposit, full payment, fee or Finance record is created at request time. Finance must own a separately approved future financial contract. No additional Customer or Merchant app is introduced. Public/commercial activation remains gated by the applicable policy and operational decisions.
- **Future capabilities:** discover and evaluate new opportunities beyond the above list. Do not scaffold speculative services or create an app for every customer activity. Shared identity, authorization, finance, maps, media, notifications and design should reuse proven owners where appropriate; separate responsibilities where necessary.

## Business accounting and company administration

Provide one lightweight private bookkeeping workspace for an authenticated
Merchant. It presents receivables, payables, parties, invoices, receipts,
payments, expenses, cash accounts and statements, with optional wage records.
Allow opening balances, partial payments, corrections, sharing a selected
document and recovery on a verified account. The Merchant controls the
private book. Operator and Store grants do not confer access to it.

Provide Company Administration in Operator with Internal Finance and Employees.
Internal Finance uses the same accounting capability with separate ownership.
Show company income, expenses, obligations, cash and period results with
source references and completeness indicators. Platform Finance continues to
own real money, custody, wallets, settlement and payout. Company reports
reference eligible financial effects without counting them twice.

Bound employee administration to employment records, departments, jobs,
required documents and shifts. Authorized users can record agreed wages,
period entitlements, advances and payments and see the remaining amount.
Employment grants no identity or financial authority. Full statutory payroll,
tax filing and automatic bank connections remain outside the initial scope.

The [business accounting decisions](BTHWANI-BUSINESS-ACCOUNTING-DECISIONS.ar.md)
define the design boundaries. Verify the private book, recovery, company
financial readback and staff permissions in the owning issues. Commercial,
legal and production activation require separate authorization.

## Competitive outcomes and market validation

BTHWANI aims to earn repeat use through reliable, low-effort journeys and
sustainable value for Customers, Merchants, Captains and the platform. For
material capabilities, state the user problem, expected outcome and how it can
be measured. Treat a competitive advantage as a hypothesis until supported by
comparable evidence. No governance process guarantees market leadership.

Assess differentiation in the affected journey, including completion time,
errors, trust, service reliability and costs where relevant. Compare equivalent
tasks with available alternatives using lawful, current evidence. Record the
scope and limitations of comparisons. Feature counts and promotional claims
alone do not establish superiority.

For material commercial experiments, define the target segment and area,
hypothesis, success and guardrail measures, duration, cost limits and stopping
or expansion conditions before running them. Use appropriate comparison groups
where feasible. Measure completed orders, repeat use, merchant outcomes and
platform contribution after variable costs where relevant. Distinguish sales
from settled funds and correlation from incremental impact. Account for
incentives, seasonality and missing data. Protect consent and minimize data.

Expansion requires evidence proportionate to the decision and explicit
authorization for actual spending, commercial terms, providers and launch.
When evidence is insufficient, record uncertainty and propose a bounded
experiment or defer expansion. Keep protected decisions separate from local
synthetic development. The [market study](audits/STORE-DISCOVERY-STRATEGY.ar.md)
contains hypotheses and example economics, not verified market share or
approved commercial terms. Follow [development acceptance](DEVELOPMENT.md#decision-quality-and-market-evidence)
for evidence and decision records.

## Delivery and acceptance

Describe material domain work in terms of a usable outcome across the affected
roles. For example, appearance editing includes the permitted settings and
sections, faithful preview, authorized publication and recovery. Evaluate
accessible reordering where it serves the admitted experience. Reference
capabilities inform the choice of solution and reveal gaps. Product decisions
and explicit deferrals still determine scope.

Build coherent vertical slices in the new architecture; establish requirements, domain ownership, contracts, acceptance, and review needs before implementation. Investigate references proportionately; select or build qualified assets, implement, integrate and verify. No inherited-stack stabilization gate, mass rewrite, all-domain scaffolding or mandatory research of all references before first delivery. Build independently of the old workspace and research lab. Keep Development Ready, Product Ready and Production Ready distinct.

Verify actual journeys: identity/role admission; Merchant-to-published Store; Store orderability; catalogue-to-eligible Offer; discovery/content/promotions; single-Store checkout; multi-Store partial outcomes; platform delivery; Store-affiliated delivery; pickup; private order communication; early contact and bounded exceptions where admitted; order adjustment/refund; commission remittance; beneficiary settlement; eligible funding, COD, transport and other admitted capabilities. Exercise real owners, applicable surfaces, denial, failure, concurrency, restart and durable readback. Historical capability and proof counts are discovery inputs, not adopted status or another tracker. Maintain an explicit scope and reason for deferring a reference capability; no silent removal of agreed requirements. FieldMarketer and future capabilities are not initial acceptance prerequisites. An initial releasable scope must explicitly name included actors/journeys, supporting capabilities, applicable devices, exclusions and observable acceptance evidence, without implicit loss of approved future scope. No invented launch date, commercial scope or release approval.

Accept each incremental change against 100% of its applicable mandatory criteria at the exact source, artifact and environment. Include affected journeys and dependencies. Unrelated unfinished product capabilities do not block integration. Assess complete journeys and release readiness separately. See [architecture](ARCHITECTURE.md), [development](DEVELOPMENT.md) and [agent instructions](../AGENTS.md). Actual protected commercial/legal/financial/production/privacy decisions require owner authorization; development acceptance is not launch authority.

## Source references

- [Existing BTHWANI portfolio](https://github.com/bthwani3-netizen?tab=repositories): primary discovery reference for previous capabilities and achievements; not the new product authority or an automatic dependency. Verify exact component provenance, including still-accessible original Fleetbase-derived sources, rather than infer repository equivalence from names. Follow [reference-driven adoption](ARCHITECTURE.md#reference-driven-adoption) for comparison and qualification.
- [Intelligent platform implementation reference](https://github.com/bthwani3-netizen/samrim/blob/0fae2b0300eb9985a23e04b254f9110962b75fb9/docs/reference/intelligence-implementation-reference.md): ideas for embedded intelligence, role-specific assistance and AI-independent operation. Evaluate useful capabilities against current product requirements and actual domain contracts. The reference grants no implementation, activation or spending authority.
- [Sambthwani](https://github.com/bthwani3-netizen/Sambthwani), [Samrim](https://github.com/bthwani3-netizen/samrim), [historical work tracking](https://github.com/bthwani3-netizen/bthwani-work-tracking): ideas only.
- Research candidates and admission policy: [ARCHITECTURE](ARCHITECTURE.md). This repository is the new product authority.

- [Laravel Referrals](https://github.com/pdazcom/laravel-referrals), [RefRef](https://github.com/amicalhq/refref), [Laravel Affiliate](https://github.com/a2zwebltd/laravel-affiliate), [AffiliateTracking](https://github.com/thebigasif/affiliate-tracking), [OpenPartner](https://github.com/getcoherence/openpartner), [Dub](https://github.com/dubinc/dub.link) — Referral research candidates only, not approved dependencies. Recheck availability, license, compatibility and actual behavior; discover better alternatives as needed.
