# Tasks

- [x] Ignore blank CSV lines and preserve original line numbers in `catalogue-import.ts`.
- [x] Mark failing row and report exact CSV line number in `CatalogueImport.tsx`.
- [x] Add `catalogue-import.test.cjs` to `infra/dev/client-tests.json`.
- [x] Verify with `pnpm run test:client` (358/358 passed).
- [x] Run `operator:build:web`, `shared-catalogue` Chrome journey, and `check:live`, then commit checkpoint and update issue #24.

Verification (2026-12-22):
- `pnpm run test:client`: 358/358 passed (including 4 new `catalogue-import.test.cjs` tests).
- `pnpm exec nx run operator:build:web`: passed (4.8s).
- `pnpm run check:live`: passed (17s — Biome, docs, client/theme tests, workspace guard, Nx affected typecheck).
- `verify_dev.py --shared-catalogue-only` (Chrome): 10/10 checks passed (39s), including blank-line CSV import, simulated row 3 failure (`توقف هنا` + exact line number), and retry skipping the already-added row.
- Not verified here: native Android/iOS runtime (Operator web scope only). No push performed.
