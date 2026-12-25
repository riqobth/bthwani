# Plan — Assisted global shopping

Owners: [#91](https://github.com/riqobth/bthwani/issues/91), [#23](https://github.com/riqobth/bthwani/issues/23), [#52](https://github.com/riqobth/bthwani/issues/52), [#55](https://github.com/riqobth/bthwani/issues/55), [#57](https://github.com/riqobth/bthwani/issues/57).

## Architecture

1. **PostgreSQL schema (forward migration):**
   - `shopping.requests` (external URL, options, quantity, customer, state, revision).
   - `shopping.quotes` (itemized amounts, currency, expires_at, accepted_at, revision).
   - `shopping.purchase_attempts` (idempotent command_id, state `pending`/`confirmed`/`failed`/`unknown`, internal reference).
   - `shopping.hub_receipts` (received_at, condition, photos/evidence reference, operator).
   - Reuse existing `fulfillment` assignment/custody owners for the local leg with explicit group metadata.
2. **Go owning module (`backend/internal/modules/shopping/`):**
   - Strict state machine guarding quote expiry, revision fencing, unknown purchase recovery and hub-receipt gate before local dispatch.
   - Zero real external HTTP purchases; synthetic adapter interface only.
3. **HTTP contract & generated bindings:**
   - Customer: create request, list/read own requests, accept/reject quote, track stage.
   - Operator: review queue, issue quote, record purchase/reconcile unknown, record hub receipt, create manual grouped local assignment.
4. **Applications:**
   - Customer Expo route (request form, itemized quote review with countdown, stage tracker).
   - Operator Web feature (`apps/operator/src/features/shopping/`) using `useOperatorScopedAccess` and `OperatorWriteScope`.
5. **Verification:**
   - SQL state-machine, concurrency, idempotency and permission tests.
   - Go unit tests for quote math, expiry and unknown-outcome classification.
   - Isolated HTTP/Postman and Real Chrome journeys across Customer and Operator.
