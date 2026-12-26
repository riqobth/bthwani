# Plan

Reuse the active Geography projection and existing Customer location picker.
Group cities by their stable IDs. Filter published Stores by their active
delivery service areas and retain the existing area and address selections.
The Store and Geography owners remain authoritative for eligibility.

The [Tawseel One audit](../../docs/audits/COMPETITOR-TAWSEELONE-2026-12-21.ar.md)
records the city entry point. The [previous plan](../351-customer-browsing-location/plan.md)
records the Fleetbase Storefront location comparison and the decision to use
BTHWANI's own Customer address and service-area contracts. No location provider
or reference code is imported.

Verify the search rules with unit tests and the picker, filters and recovery
with the real Customer Web bundle using fictional data.
