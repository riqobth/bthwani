# Plan

1. Filter empty/whitespace-only CSV lines in `apps/operator/src/features/catalog/catalogue-import.ts` while preserving original CSV line numbers in error messages and bounding parsed data rows to 100.
2. Track `stoppedIndex` in `apps/operator/src/features/catalog/CatalogueImport.tsx`, mark the failing row `'توقف هنا'`, and report the exact CSV line number in the recovery alert.
3. Add `apps/operator/src/features/catalog/catalogue-import.test.cjs` registered in `infra/dev/client-tests.json`.
4. Extend `tests/journeys/catalogue/shared-catalogue-browser.cjs` with blank-line import, simulated row failure, and retry skipping already-added rows.
