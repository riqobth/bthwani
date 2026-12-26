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

The Content domain owns the immutable, rights-recorded category icon library.
It accepts bounded PNG uploads, decodes and re-encodes them, and serves public
images only while an active category references them. Category owners validate
references and retain their existing revision and audit rules. Operator
provides upload, preview and selection, and Customer renders the selected image.

For icon uploads, Fleetbase Storefront at
`1b6c0b07a850e8253ec6609632b9af8165a0c3f5` provides the preview and upload
interaction in `addon/components/storefront/product/category-form.hbs` and
the file-link behavior in `tests/unit/controllers/products/category-icon-upload-test.js`.
Fleetbase Core API at `7e06d9c47c8ea7fc0a12c7858be93df46d2dcc04` exposes
the file relation in `src/Models/Category.php` and its URL in
`src/Http/Resources/Category.php`. Adapt the interaction while retaining
BTHWANI's platform ownership. Shopify documents standard product categories
and product media as separate responsibilities in its
[taxonomy](https://help.shopify.com/en/manual/products/details/product-category)
and [media](https://help.shopify.com/en/manual/products/product-media/add-media)
guides. BTHWANI uses a bounded, reusable PNG library with recorded usage rights
and active-category publication. No reference source or hosted service is imported.

The Operator workspace uses Ant Design tabs and existing category, proposal and
request owners. Catalogue creation validates the category and records a replay
receipt in the same transaction. Variant creation retains the existing category.
The existing Fleetbase category selection and hierarchy comparison above applies.
