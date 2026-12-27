# Plan

Use the existing Customer discovery, Store and shared UI owners. Adapt the
observed category, card and navigation patterns with BTHWANI's design tokens,
licensed icons and original assets. Do not import competitor code, artwork,
branding or text. Reuse the existing category registry and published data.

The [central taxonomy plan](../348-central-product-taxonomy/plan.md) records
the Fleetbase Storefront revision `1b6c0b07a850e8253ec6609632b9af8165a0c3f5`
and its category navigation paths. Its hierarchy and selection inform the
existing BTHWANI category contracts. Keep Store media ownership and review
with the Store domain and reuse the existing appearance access rules.

Validate with focused browser journeys and affected type checks, then run
`pnpm run check:live`. Compare desktop and mobile-width previews. Record
unavailable device-only or external evidence explicitly.

For independent services, extend the discovery destination contract and seed
the assisted shopping category in a forward migration. Preserve existing
Operator configuration and the Store-only assignment restriction. Route to
the existing shopping, parcel and ride journeys, and remove their account
links. Verify category visibility, ordering and navigation with synthetic
data and the Customer and Operator Web consumers.

## Detailed Implementation Plan

### Customer navigation and presentation

Use the existing marketplace category registry, destination handlers, published
Store offers and cart review. The horizontal rails open the existing category
and Store filters. Preserve the full category view, search, pagination,
availability and checkout validation. Use the shared UI controls and design
tokens, with BTHWANI branding and accessible labels. Verify narrow and wide
Web presentations and keyboard navigation.

### Store images and publication

The Merchant Store settings editor uploads a logo or cover with rights
confirmation and alternative text. The Store domain validates and re-encodes
the image, stores immutable sanitized content, and creates a revisioned
private draft. The Operator Store appearance editor reviews that revision
and publishes, returns or restores an earlier publication. Mutations check
the expected revision and the actor's authority. Customer reads expose only
the current published revision. Removing an image takes effect on publication,
and previous image URLs are revoked. Missing images retain the shared fallback.

The migration is additive. Keep existing Store appearance and product images
independent. Deploy the migration before the API and applications. Validate
SQL authority, image bounds and format, conflicting edits, publication,
withdrawal and restoration using local fictional data. Verify the HTTP routes
through the development gateway and the Merchant, Operator and Customer Web
journey. Record remaining native and competitor coverage limits separately.

## Ownership and change boundary

- Customer navigation and presentation live in
  `apps/customer/src/features/discovery/`, `home/CustomerNavigation.tsx`,
  `home/CustomerCartDock.tsx`, `stores/CustomerExperience.tsx`,
  `stores/StoreExperience.tsx` and `stores/StoreOverview.tsx`. The shared card and header renderers remain in
  `packages/ui-expo/src/` and `packages/brand/src/`. The original static
  marketplace illustration is removed with its unused component.
- Merchant and Operator media controls live in
  `apps/merchant/src/features/stores/` and
  `apps/operator/src/features/stores/`. Store authorization, sanitization,
  revisions and publication remain in `backend/internal/modules/merchants/`
  and `backend/internal/mediaimage/`. Private offer preferences and public
  popularity belong to `backend/internal/modules/discovery/`.
- The HTTP contract is `backend/contracts/http/openapi.json`. Generated
  Go, SQLC and TypeScript clients follow their existing generators. The
  development gateway, migration manifest and focused journey selector
  include the new routes and checks.
- Database changes are `00324_store_media.sql`,
  `00325_store_media_review.sql` and `00326_offer_favorites.sql`.
  The applied first migration remains immutable. The next migration enforces
  explicit author and reviewer modes, records review evidence, preserves
  published images and removes unreferenced drafts.

## Evidence and decisions

The December 26 read-only Android walkthrough used REA and Craft Anything.
REA evidence `ev_429bd65c8daee46ea6cf5a048ba3fa7a1d6cd322038726900e46fefefe1777ac`
and `ev_b47f1bd5b46ea2350266c11b97d1cadf96cabc9fe8b2791c4eb56996742e10cd`
record navigation observations. Craft evidence
`ev_33e2da80d51ba5be0a34c06b44e046fabfd0686361389e02a440c5ca9811ecd7`
records the investigation. No competitor order, payment, message or account
mutation was submitted. These observations do not establish hidden behavior.

The [central taxonomy plan](../348-central-product-taxonomy/plan.md) records
the Fleetbase revision and paths used for category hierarchy. BTHWANI reuses
its own category, offer, cart, appearance and authorization contracts. The
visual structure is adapted with BTHWANI tokens and icons. Competitor artwork,
branding and code are excluded. Three fresh-context reviews examined the
media authority, recovery and navigation boundaries. Their findings informed
the explicit SQL role checks, review previews, history retention and tests.

## Verification and rollout

Run `pnpm run check:live`, `pnpm run check:fast` and build the affected
Web applications. The isolated `store-appearance,favorites` journeys cover
SQL authority, conflict and recovery, Merchant/Operator/Customer publication,
private favorites, popularity and invoice navigation. Postman verifies local
HTTP contracts. The marketplace browser journey covers narrow and wide
layouts, keyboard dismissal, search transfer and header shortcuts.
The Customer search keeps the current query when switching between Store and
product results. The header opens order notifications, support and favorites.
The separate [handover plan](../350-customer-order-handover/plan.md) covers
order history filters and their scoped HTTP contract.
Embedded preview isolation is verified separately across the four apps.
The [tasks](tasks.md) record the remaining coverage limits.

Apply migrations before deploying the new API and clients. Rollback of the
application can retain the additive schema and publication data. A database
correction requires a reviewed forward migration. No production deployment,
external image import or competitor account change is included.
