# Domain intelligence and Arabic offer discovery

## Shopping custody attention

Operator overview shows up to five recent delivered shopping items whose
financial policy is still required. Read the existing Finance evidence
projection under the current Operator session. Show the source event time,
currency and accepted quote components as a quote, never as a payable amount.
Returns are not payable work. The action opens the exact evidence in the
ledger, including after newer events arrive. Missing, denied and failed reads
are distinct from an empty result; stale responses cannot cross sessions or
replace a newer read. Pagination bounds the overview and links to the ledger
for the complete evidence list. No model or financial write is involved.

Reference: Fleetbase Storefront
[`AnalyticsController::attention`](https://github.com/fleetbase/storefront/blob/6d9ab8f91d26e007c7773f99b560737dd6a476f3/server/src/Http/Controllers/AnalyticsController.php)
reads actionable records from the owning domain and identifies the oldest
pending order. BTHWANI reuses its scoped Finance custody projection and exact
ledger referral. No upstream source is imported. A general sales analytics
aggregate cannot establish a shopping settlement obligation.

The authenticated Chrome journey verifies failed and denied reads, retry,
an obsolete response after a newer read, and the exact evidence referral
after a newer return. The combined qualification passed 75 checks in about
33 seconds, including 13 Postman requests and 24 assertions. The Operator
Web build, `check:live` and `check:fast` passed. The bounded 100x check
detected an isolated mutation that included returns as payable attention.
The rendered Operator card was inspected at desktop width. This increment
uses no model or financial write; broader intelligence acceptance remains open.

## Outcome

Advance [#60](https://github.com/riqobth/bthwani/issues/60) with useful
intelligence owned by the relevant domain. Across Customer, Merchant, Captain
and Operator, reuse authorized context and derive safe defaults to reduce
repeated entry. Preserve explicit review for consequential actions.

## Current increment

Catalog ranks published Store offers by exact ID, exact title, title prefix,
title match and other matching tokens. Arabic diacritics, alef variants and
Arabic/Persian digits are normalized for search only. Ties use offer ID.
Customer consumes the ranked results with a bounded search input, delayed
requests, stale-response protection and explicit retry on failure. Existing
checkout validation remains authoritative. No model or paid provider is used.

## Other role guidance

Captain task priority now comes from Fulfillment, with custody work first and
expiring offers next. The board hides offers that expire locally. Merchant
catalogue exposes owner-derived stock attention and a direct review filter.
Operator analytics links nonzero pending Store, support and settlement counts
to their existing authorized sections. These are read-only suggestions and
never change stock, assignments or financial records automatically.

## Store basket budget preview

Catalog reads current published offers and compares their merchandise subtotal
with the Customer's optional budget using exact minor units. It rejects
unavailable quantities, mixed currencies, duplicate lines and overflow.
The preview reads only the requested offer identities through the same bounded
public catalogue projection used by cart readback. Missing or no longer
saleable offers fail the comparison.
Customer verifies the quoted offer details against the reviewed cart before
showing the difference. The preview excludes fees and discounts, creates no
reservation and never changes the cart or authorizes payment.
Customers can copy the reviewed merchandise total into the budget field
and edit it before comparison. The copied amount uses the currency's exact
precision. Changing the budget clears the previous comparison.

## Acceptance and remaining work

- Verify publication and Store scope, deterministic ranking, empty results,
  invalid input, malformed responses and outage behavior.
- Verify the actual browser journey and retained cart behavior against a
  compatible synthetic runtime before claiming integrated acceptance.
- Continue owner-backed defaults and explainable recommendations for Merchant,
  Captain and Operator. Validate
  each at its domain owner with permissions, freshness and recovery evidence.
- Forecasts and optional assistants require separate quality and cost evidence.
  Model activation, paid usage and production release remain owner decisions.

## Verification evidence

At `e971be8`, `pnpm run check:live` passed affected lint, documentation,
workspace, Go, client and type checks. The clean-source `./dev` qualification
passed 604 runtime checks, source regeneration/lock parity, recovery and
cleanup. The runtime checks cover existing integrated journeys. Focused Go and
client tests cover ranking and stock signals. Interactive visual and native
device acceptance for the changed screens remains open. Optional native exports
were not run. No production activation or paid model use was tested.

At `f7e24f3`, affected `check:live` checks passed. The source snapshot used for
`./dev` passed 607 runtime checks, including budget preview against the API and
database, generated file and lock parity, and cleanup. Focused tests cover
currency parsing, invalid responses, scope and arithmetic. Budget UI visual and
native device acceptance remains open.

The editable budget suggestion passed `check:live` and the focused
`budget/live-browser.cjs` journey against the synthetic preview using Chrome.
The journey checks failure, retry, overage, result clearing and responsive
layout at 320, 390 and 1024 pixels. A 390-pixel screenshot was inspected.
Native device acceptance remains open.

## Editable merchandise budget proposal

After a successful current-price comparison, the Customer can request a
proposal using the current Store cart. Suggested quantities fit the merchandise
budget and do not exceed the reviewed quantities. The Customer can edit them,
remove a line with zero, or discard the proposal. Applying changes only the
local cart after checking that its reviewed terms and quantities still match.
Checkout remains a separate confirmation and revalidates availability and price.
Delivery fees and discounts remain outside this budget.

## Marketplace barcode discovery

Customers can search participating Stores by an exact validated GTIN, compare
current sale units and prices, and open the corresponding Store with the
barcode prefilled. Search reads only published, saleable offers from Stores
with explicit marketplace consent. Direct-only Stores remain accessible by
their existing links. No cart or order is changed.

Customers may compare the announced cost of a requested quantity against an
optional budget in one selected currency. Offers with insufficient announced
stock are identified. Delivery and discounts remain outside the comparison.
The Store and checkout revalidate availability and price before commitment.
Opening an offer carries the compared quantity to the Store. The Customer
explicitly adds it to the existing cart, subject to current stock, cart limits
and unchanged offer terms. Navigation alone never changes the cart.

For each returned page, mark the lowest available price only when at least
two Stores share the same sale unit and currency. Ties are shown together.
The comparison excludes delivery and discounts and makes no claim about
offers on other pages.

## Compare a complete Store basket

An optional read-only comparison may match a reviewed Store basket against
other marketplace-consenting Stores. Require a unique exact GTIN for each
source and target offer, identical sale-unit labels and currency, and enough
announced stock for every quantity. Exclude measured packs until their exact
measurement can be compared. Never disclose barcode assignments or suggest
partial substitutions. Source and target must both consent at the time of the
read. Bound each page and disclose that delivery and discounts are excluded.
Comparison identifies each participating Store by name and opens its public
Store page on request. Comparison never changes a cart, reserves stock or
authorizes payment.

## Merchant current order counts

The Merchant overview shows current pending, accepted and ready counts for
the selected Store across all order pages. Counts exclude completed, cancelled
and rejected orders. The overview identifies the read time, offers refresh
and opens the active order queue. Missing or denied reads remain unknown.

## Marketplace Store search relevance

For a nonempty query, rank the exact Store number first, followed by exact
normalized name, name prefix, name match and other matching public fields.
Use Store ID to break ties. Explicit name and availability ordering remains
available. Normalize Arabic and Persian digits for search without changing
stored names or identifiers. Catalogue search also normalizes canonical Unicode
composition so pasted decomposed Arabic names match their stored equivalents.

## Merchant stock attention

Show when the application received the full authorized catalogue read used
for the counts. Clear the timestamp and counts when a refresh fails.

The overview separates the number of active offers with empty stock from
those with low stock using the Catalog owner's current attention signal.
Each action opens the corresponding filtered catalogue. An unavailable read
remains unknown and resolved signals disappear after refresh.

## Operator settlement attention

The ledger shows unsettled orders lacking captured commission terms first.
Operators can filter to these blocked orders and refresh the queue. The
interface identifies the last successful read and keeps settlement disabled
when terms are absent. No historical terms are inferred.

Opening the ledger from a specific order selects that exact order number.
Manual queue searches continue to match partial order, Store and currency text.
Changing the search or selecting the missing-terms filter clears the referred
order context. Navigation and filtering never settle an order.

Re-entering the ledger or changing the referred order reloads its authorized
data. Failed reads clear stale rows and receipt times, and delayed responses
cannot replace a later read.

The Merchant overview reads the authorized catalogue again on each visit.
Opening a stock-review filter or a ranked item's stock first refreshes the
catalogue used by the destination. A late read from an earlier visit cannot
replace the current counts. A failed handoff remains on the overview for retry.
