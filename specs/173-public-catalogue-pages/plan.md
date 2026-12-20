# Plan

Add a bounded Catalog SQL read and optional HTTP cursor. Load the first page from the Customer Store, request subsequent pages on navigation, and retain full reads for global sorting and missing cart reconciliation. Verify PostgreSQL parity and actual Customer navigation. Existing image metadata and text search remain separate unpaged reads.
