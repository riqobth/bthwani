# Tasks

- [x] Extend the typed contract, job validation and measured creation dispatch.
- [x] Add explicit CSV/workbook mapping and reviewed measured commands.
- [x] Verify SQL, client and Merchant acceptance, including recovery.

## Evidence

- Fresh PostgreSQL through migration 283 and `catalogue_import_fixed_packs.sql`
  pass. The fixture covers authorization, revocation, malformed input, duplicate
  variants, changed-command conflicts, replay, comparison, order snapshots and
  stock reservation/release.
- Merchant typecheck and Web export pass. The focused parser suite passes
  12 tests and the API-client suite passes 246 tests.
- The focused shared-catalogue browser journey passed CSV and measured
  workbook creation, public comparison, existing-offer refusal and
  lost-response recovery against the isolated API and PostgreSQL.
  The final shared Web exports passed.
- The sampled 100x property checks the real import parser against exact
  integer arithmetic. Ten selected single-edit mutations were caught.
