# Plan

Reuse the Customer header, existing service-area filter and authorized saved
address read. Keep the browsing selection in memory and scope private labels
to the verified session. The checkout remains responsible for its own
destination selection and validation.

The [Tawseel One audit](../../docs/audits/COMPETITOR-TAWSEELONE-2026-12-21.ar.md)
records the city and address entry point. The existing BTHWANI address and
Store contracts own eligibility. No competitor assets or account data are
imported. Verify the shared header and Customer browsing in Web with
fictional data, including account changes and failed reads.

Fleetbase Storefront at `1b6c0b07a850e8253ec6609632b9af8165a0c3f5`
separates Store locations and their place data in
`addon/models/store-location.js` and
`addon/components/modals/store-location-form.hbs`. Those paths describe
Merchant locations. BTHWANI retains its existing Geography owner for Customer
addresses and service areas and uses its own authorized read and selection.
No reference implementation or location provider is imported.
