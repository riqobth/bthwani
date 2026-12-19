# Spec 146 — Captain COD Cash Custody & Handover Settlement

**Status:** Draft (Cycle 7)
**Issues:** #55 (Store fulfilment, dispatch and fleet operations), #23 (Commercial agreements & cash settlement)

## Goal
Track explicit cash-on-delivery (COD) collection by Captains and cash handover settlement to Operators in the double-entry `finance` ledger, without ever inferring cash collection from delivery completion.

## Invariants
1. **Explicit Cash Collection (Never Inferred):** Completing delivery (`stage = 'delivered'`) does not create a cash custody record or ledger posting. Only an explicit `POST /captain/deliveries/{id}/cod-collect` call by the assigned active Captain records cash receipt.
2. **No Double Collection on Wallet-Paid Orders:** Orders with an existing `order_hold` journal entry in `finance.journal_entries` cannot be recorded as COD (`409`). Zero-total orders (`total_minor < 1`) are likewise excluded (`409`).
3. **Zero-Sum Double-Entry Ledger:**
   - `cod_collect`: debits `('platform', 0, 'clearing', currency)` by `-amount_minor`, credits `('captain', actor, 'escrow', currency)` by `+amount_minor`.
   - `cod_handover`: debits `('captain', captain_person_id, 'escrow', currency)` by `-amount_minor`, credits `('platform', 0, 'clearing', currency)` by `+amount_minor`.
   - Both accounts are ensured and locked ordered by `id FOR UPDATE` before posting.
4. **Strict Idempotency:** `collect_request_id` and `handover_request_id` are unique UUIDs. Retrying with the same UUID for the same order returns the existing record; reusing it for a different order returns `409`.
5. **Role Isolation:** Captains see only their own escrow balances, pending delivered COD orders, and custody records (`404` if not an active linked Captain). Operators list all custody records and settle handovers (`403` if not an active Operator).

## Changes
- Migration `backend/database/migrations/00119_captain_cod_custody.sql` (+ checksum in `infra/dev/migrations.sha256` + `v119` probe in `tools/locked-migrate/verify.py`)
- Contract `backend/contracts/http/openapi.json` (`CodRequestInput`, `CodCustodyRecord`, `CodPendingOrder`, `CodCurrencyBalance`, `CaptainCodCustodySummary`, `cod_collect`/`cod_handover` on `LedgerEntrySummary.referenceType`, 4 endpoints) + codegen (`sqlc`, `oapi-codegen`, `openapi-typescript`)
- Backend `backend/internal/modules/finance/{internal/queries/query.sql,cod_custody.go,cod_custody_test.go}`
- API Client `packages/api-client/src/{contracts.ts,validation/,operations/}` + unit tests
- Captain UI `apps/captain/src/features/delivery/{CodCustodyPanel.tsx,CaptainNavigation.tsx,CaptainScreen.tsx}`
- Operator UI `apps/operator/src/features/finance/{LedgerTables.tsx,CodCustodyPanel.tsx,LedgerOverviewPanel.tsx}`

## Verification
- `python3 -B tools/locked-migrate/verify.py` (including `v119` upgrade probe)
- `cd backend && go test -race ./internal/modules/finance/... ./cmd/api/...`
- `pnpm run check:live`
