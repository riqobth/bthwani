# Plan

The Store owner already records `store_drafts.published_at` when it publishes
a profile and clears it on withdrawal. Project that timestamp through a
read-only view restricted to the existing direct Store population. Join it in
the existing public list and detail queries. The marketplace list continues to
require marketplace consent.

Add the optional `publishedAt` field to the HTTP contract for compatibility with
older clients and servers. Render an explicit recent-publication ordering
choice, retaining the current default and stable pagination.

The [Tawseel One audit](../../docs/audits/REFERENCE-INVENTORY.ar.md#tawseel-one)
records the recent Stores entry point. The [navigation plan](../349-marketplace-visual-navigation/plan.md)
records the Fleetbase Storefront reference and adaptation decision. Reuse the
BTHWANI Store publication owner. No competitor code or assets are imported.
