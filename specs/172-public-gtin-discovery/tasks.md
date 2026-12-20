# Tasks

- [x] Add a scoped, indexed public GTIN read with existing visibility rules.
- [x] Route valid complete barcode searches and preserve ordinary search.
- [x] Verify SQL visibility, pickup eligibility, HTTP behavior and migration compatibility.

## Evidence

- PostgreSQL migration verification passed 286 checks, including the new visibility fixture.
- Focused HTTP and Chrome journey passed 98 checks with a rebuilt API and Customer Web bundle.
- A disposable PostgreSQL benchmark with 2,000 synthetic offers measured full pickup projection at 49.5–62.4 ms and 333,786 bytes, and exact GTIN projection at 10.0–15.4 ms and 168 bytes. These are database timings and JSON text sizes, excluding network and rendering. Reproduce with `backend/database/benchmarks/public_gtin_discovery.sql` on a disposable migrated database.
- The initial Store screen still fetches the full catalogue. Pagination and the corresponding cart reconciliation remain open under #24.
