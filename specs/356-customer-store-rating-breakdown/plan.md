# Plan

The existing discovery function returns only count and total. Extend that
public aggregate with five ordered counts through an additive migration and
the canonical HTTP contract. Validate internal consistency at both Go and
TypeScript boundaries. Use the existing Customer Store summary and review list.

The [Tawseel observation](../../docs/audits/COMPETITOR-TAWSEELONE-2026-12-21.ar.md)
and the supplied screenshot show a rating dialog with five bars. REA observed
the current Android screen without submitting a write. Craft 0.5.0 compared
the two observed fulfillment states in Clean Room. No competitor code or
artwork is reused. Fleetbase Storefront revision
`1b6c0b07a850e8253ec6609632b9af8165a0c3f5` exposes individual review ratings in
`server/src/Http/Resources/Review.php`. BTHWANI retains its anonymous aggregate
and moderated review ownership. The UI adapts the interaction using existing
tokens and accessible controls.

Verify the aggregate for published and unpublished Stores, zero ratings and
all score buckets. Exercise the real Customer dialog and review navigation in
Web, including failed reads and keyboard dismissal.

## Consistency analysis

The specification, migration, HTTP schema and UI all use ascending score order
for transport and descending order for display. A count or weighted-total
mismatch is rejected. No new write path or role is introduced.
