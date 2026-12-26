# Plan

Extend the existing catalogue category owner with parent, icon and ordering
metadata. Keep Store classification and independent service routing distinct.
Use forward migrations and enforce active category selection for new offers.
Expose the active tree through the canonical HTTP contract. Connect Operator
management, Merchant proposals and Customer discovery. Verify database
authorization, concurrent edits, category retirement and real Web journeys.

Use a platform-owned discovery registry for Store, parcel and ride destinations.
Only Store destinations can be assigned to Stores or selected during onboarding.
Replace the free-text activity column with a category reference. Expose Operator
management and assignment, Merchant selection and category requests, and
Customer discovery. Each service retains its own authorization and workflow.
The Operator discovery page provides searchable category management, visual
icon choices, editable suggestions, visibility confirmation and revision-checked
atomic ordering. Category identities remain stable through renames.

The existing BTHWANI Catalogue and Store domains remain the write owners.
Fleetbase Storefront at `1b6c0b07a850e8253ec6609632b9af8165a0c3f5` provides
category navigation and selection patterns in `addon/services/network-categories.js`,
`addon/components/storefront/product/category-form.js` and
`addon/components/category-tree-select.js`. Adapt the selection and hierarchy to
platform ownership. Shopify's [standard product taxonomy](https://help.shopify.com/en/manual/products/details/product-category)
and [collections](https://help.shopify.com/en/manual/products/collections) inform
the separation of product classification and merchandising. The implementation
uses BTHWANI contracts and design tokens. Icon sources and licenses are recorded
in [third-party notices](../../THIRD_PARTY_NOTICES.md).
