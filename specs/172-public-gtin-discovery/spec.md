# Published barcode discovery

Issue [#24](https://github.com/riqobth/bthwani/issues/24)

A Customer searching a published Store by a complete valid GTIN can find the eligible offer through a bounded server-side lookup. The current Store screen still loads the initial catalogue in full. Preserve existing text and item-number search. Normalize Arabic and Persian decimal digits for the query only. Never disclose barcode assignments for unpublished or unavailable offers. Respect the existing pickup-stock option and Store publication rules.

## Acceptance

- AC1 Exact valid GTIN returns only eligible offers in the requested Store, including eligible pickup stock when requested.
- AC2 Unpublished, unavailable and other-Store offers do not appear. Invalid checksums retain ordinary search behavior.
- AC3 Existing text search and offer identities remain unchanged. The exact GTIN path uses the indexed Store/GTIN lookup.
