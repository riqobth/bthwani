# Plan

Reuse the Customer's existing authorized, cursor-paged favorite Store read and
published Store search. Keep the favorite selection scoped to the current
account. Read the full favorite list before applying it to the public results.
Refresh the list after a favorite write or an uncertain write outcome.

The [Tawseel One audit](../../docs/audits/COMPETITOR-TAWSEELONE-2026-12-21.ar.md)
records the visible all and favorite choices. The [navigation plan](../349-marketplace-visual-navigation/plan.md)
records the Fleetbase Storefront reference revision and BTHWANI adaptation
decision. The existing Discovery authorization and Store publication rules
remain authoritative. No competitor assets or code are imported.

Verify the read and selection rules with focused tests, and exercise the
actual Customer Web with fictional accounts and a paginated response.
