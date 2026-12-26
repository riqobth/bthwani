# Plan

Add a bounded Catalog SQL read and optional HTTP cursor. Load the first page from the Customer Store, request subsequent pages on navigation, and retain full reads for global sorting and missing cart reconciliation. Verify PostgreSQL parity and actual Customer navigation. Existing image metadata and text search remain separate unpaged reads.

## Marketplace scope and ranking

Fleetbase Storefront `1b6c0b07a850e8253ec6609632b9af8165a0c3f5`,
`server/src/Http/Controllers/SearchController.php`, applies authorization scope
and a bounded database result. Adopt those principles using the existing
BTHWANI marketplace consent and offer policies. The reference search serves
staff, and its organization scope and model are unsuitable for public offers.
No reference code is imported.

Use one Catalogue ranking function for both public paths. Search marketplace
offer metadata across consenting Stores, read the matching offer from the
canonical pickup-aware projection, then apply the page boundary before returning
JSON to Go. Avoid a pre-search Store cap and stock projection for nonmatches.
Keep prior database functions for runtime compatibility during rollback. The
HTTP contract and direct Store policies stay unchanged. Validate UTF-8 before
passing query text to PostgreSQL. Prove consent, page bounds and rank in SQL,
request validation in Go and the affected Customer journey in Chrome.
