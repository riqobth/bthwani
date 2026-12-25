# Implementation plan

## Ownership and transaction

Extend the existing Logistics service-request authority with
`backend/database/migrations/00275_service_execution.sql`. Keep applied migration
273 unchanged. Add the immutable `service_execution_events` table, command and
request uniqueness, quote foreign keys and state constraints. Guard accepted
snapshots and document inserts. Read quoted documents by the stored quote's
document IDs. The existing upload command invalidates the quote when a document
changes.

`logistics.record_service_execution` locks the active Operator identity, then
the global command key, then the request. A matching actor and intent replays
the original event with current readback. A changed intent conflicts. Insert the
event and advance the request in one transaction. The snapshot guard requires
the matching event and permits only the two transitions. Extend
`logistics.accept_service_quote` to replay the original accepted quote revision
in accepted, in-progress and completed states. Keep the original quote and
acceptance timestamp.

## Contract and applications

Modify `backend/contracts/http/openapi.json` and generate
`backend/internal/transport/httpapi/api.gen.go` and
`packages/api-client/src/generated/api.generated.ts`. The request projection
adds nullable `executionStartedAt` and `executionCompletedAt`. The execution
input contains `commandId`, `revision` and `action`. The receipt contains the
current request and an event with `action`, `revision`,
`acceptedQuoteRevision` and `occurredAt`.

Add `backend/internal/modules/logistics/services/service_execution.go` and
`backend/internal/modules/logistics/services/service_execution_test.go`.
Validate the bounded input and the receipt. Map invalid input to 400,
authentication to 401, role denial to 403, missing requests to 404, conflicts to
409 and unavailable or invalid results to 503.

Update `packages/api-client/src/operations/enterprise-services.ts`,
`packages/api-client/src/index.ts` and
`packages/api-client/src/product-client.test.cjs`. Validate the event against
the original command and the current request, including replay after completion.

Update `apps/operator/src/features/services/ServiceRequestsPanel.tsx` and add
`apps/operator/src/features/services/service-execution-checkpoint.ts`,
`apps/operator/src/features/services/use-service-execution.ts` and
`apps/operator/src/features/services/service-execution-checkpoint.test.cjs`.
Persist the account-scoped command before sending. Revalidate identity before
retry and require the original event to confirm success. After a conflict,
require current authorized readback and explicit acknowledgement.

Update `apps/customer/src/features/service-requests/CustomerEnterpriseRequests.tsx`,
`apps/customer/src/features/service-requests/EnterpriseRequestDetail.tsx`,
`apps/customer/src/features/service-requests/EnterpriseRequestDetail.checks.cjs`,
`apps/customer/src/features/service-requests/enterprise-request-state.ts` and
`apps/customer/src/features/service-requests/enterprise-request-state.test.cjs`.
Show progress and localized timestamps in the existing request detail.

## Verification checkpoints

1. Register migration 275 in `infra/dev/migrations.sha256` and the fixture
   `backend/database/tests/service_execution.sql` in
   `tools/locked-migrate/verify.py`. Run the fixture against disposable
   PostgreSQL, then run `python3 -B tools/locked-migrate/verify.py`. Check role
   denial, immutable quote and document binding, transaction rollback, expiry
   after acceptance, conflicting keys and replay after completion.
2. Run `go test ./internal/modules/logistics/services ./cmd/api` from
   `backend`, then `pnpm run test:client`. Test malformed input and receipts,
   denials, conflicts and unavailable responses. Check the generated outputs
   against the OpenAPI source.
3. Run `pnpm --filter @bthwani/customer run build:web` and
   `pnpm --filter @bthwani/operator run build:web`. Run the focused
   `enterprise-services` runtime journey with Postman and Chrome. The HTTP
   fixture in `tests/journeys/enterprise-services/contract.py` checks concurrent
   commands and unchanged financial, dispatch and notification records.
   `tests/journeys/operator/enterprise-service-browser.cjs` checks lost
   responses, reload and identical retry.
   `tests/journeys/enterprise-services/execution-customer-browser.cjs` checks
   progress, account switching and private reads. Saved HTTP cases live in
   `tests/journeys/contract/enterprise-services/`.
4. Run `pnpm run check:live`, `pnpm run check:fast` and
   `pnpm run lint:staged`. Record the measured results and remaining limits
   at issue 57. Review the staged content before a local checkpoint.

## Protocol and state details

The event table stores a nonzero UUID primary key, request ID, Operator person
ID, expected and resulting revisions, accepted quote revision, action and server
time. Unique request/action and request/resulting-revision keys prevent duplicate
transitions. A composite foreign key binds the event to its original quote.
The request has quote foreign keys and state constraints. Immutable record
triggers reject updates and deletes of events, quotes, documents and policy
versions. The document insert trigger locks the request and permits only
requested or quoted requests. The accepted snapshot trigger permits only a
matching event, revision increment and timestamp change.

The active Operator and identity are locked first. The execution function then
locks the command UUID using advisory namespace 81094 and its text hash, followed
by the request row. A repeated key must match the request, actor, revision and
action. Matching replay returns the original event with the current request.
The request row also serializes quote, upload, acceptance and cancellation.
Quoted documents are selected from the quote's recorded document IDs. A document
upload invalidates the current quote before committing. Acceptance replay
requires the original accepted quote revision in accepted, in-progress or
completed state.

The execution endpoint accepts a nonzero UUID, a safe positive revision below
the maximum safe integer, and start or complete. It returns the current request
and the event's action, resulting revision, accepted quote revision and time.
The handler maps invalid input to 400, authentication to 401, role denial to
403, missing requests to 404, revision/key conflicts to 409 and unavailable
results to 503. The API deadline is six seconds. A timeout or deadlock leaves
the command available for explicit retry.

The ten existing request and page operations use the optional
`X-BTHWANI-Service-Projection` header. An absent header selects the 18-field
legacy projection. Progress states map to accepted for that projection.
Exactly one value of 2 selects the 20-field projection. Invalid and repeated
values fail before a write. Responses vary on the header. Policy and private PDF
operations retain their existing contracts. The new execution endpoint always
returns the new receipt.

The client checks exact field counts, state/timestamp relationships, quote
binding and event identity. A start replay may return an in-progress request at
the event revision or a completed request one revision later. Completion must
return the event revision and completion time. The Operator stores only the
account scope, request ID, command UUID, revision and action under
`bthwani.service-execution.v1.<scope>.<commandId>`. It rechecks identity before
sending. An exact saved command may be retried even when another tab saved a
different command. New commands wait until recovery is complete. Conflict
acknowledgement rechecks the current request. Navigation revisions prevent
late responses from replacing a later selection or quote dialog. The Customer
renders the status and both timestamps using the product's Aden time formatter.

## Incremental verification

1. Apply the new migration on disposable PostgreSQL and run
   `backend/database/tests/service_execution.sql` plus the existing request
   fixture. Check denied actors, immutable snapshots, post-acceptance insert
   denial, quote-bound documents, rollback and execution after quote expiry.
2. Generate both contracts using the pinned oapi-codegen and
   openapi-typescript tools. Run
   `cd backend && go test ./internal/modules/logistics/services ./cmd/api`
   and `go vet ./internal/modules/logistics/services`. Check all ten legacy
   and v2 response paths, malformed headers and no writes on rejection.
3. Run `pnpm run test:client` and the focused checkpoint tests. Check
   different account scopes, competing saved commands, corrupted storage,
   identical retry and delayed navigation.
4. Build Customer and Operator with `pnpm --filter @bthwani/customer run build:web`
   and `pnpm --filter @bthwani/operator run build:web`. Run the focused journey
   with the project's Node, Go, locked migration, Chrome and Postman tools.
   The HTTP fixture checks concurrent commands, legacy readback and unchanged
   financial, dispatch and notification records. Browser checks exercise
   lost responses, navigation, account switching and scoped accessibility.
5. Run `pnpm run check:live`, `pnpm run check:fast`,
   `pnpm run lint:staged` and the full locked migration verifier. Record
   measured results and remaining limits at issue 57.

## Exact file boundaries

The following files are created or modified for this slice. The Go and
TypeScript generated files are regenerated from the OpenAPI source.

- Modify `apps/customer/src/features/service-requests/CustomerEnterpriseRequests.tsx`
- Modify `apps/customer/src/features/service-requests/EnterpriseRequestDetail.checks.cjs`
- Modify `apps/customer/src/features/service-requests/EnterpriseRequestDetail.tsx`
- Modify `apps/customer/src/features/service-requests/enterprise-request-state.test.cjs`
- Modify `apps/customer/src/features/service-requests/enterprise-request-state.ts`
- Modify `apps/operator/src/features/services/ServiceRequestsPanel.tsx`
- Modify `backend/contracts/http/openapi.json`
- Modify `backend/internal/modules/logistics/services/service_requests.go`
- Modify `backend/internal/modules/logistics/services/service_requests_test.go`
- Regenerate `backend/internal/transport/httpapi/api.gen.go`
- Modify `infra/dev/check-fast.cjs`
- Modify `infra/dev/check-fast.test.cjs`
- Modify `infra/dev/client-tests.json`
- Modify `infra/dev/migrations.sha256`
- Modify `infra/dev/runtime_journeys.py`
- Modify `infra/dev/test_runtime_journeys.py`
- Regenerate `packages/api-client/src/generated/api.generated.ts`
- Modify `packages/api-client/src/index.ts`
- Modify `packages/api-client/src/operations/enterprise-services.ts`
- Modify `packages/api-client/src/product-client.test.cjs`
- Modify `tests/journeys/contract/enterprise-services/.resources/definition.yaml`
- Modify `tests/journeys/enterprise-services/contract.py`
- Modify `tests/journeys/enterprise-services/postman_fixture.py`
- Modify `tests/journeys/merchant-store-access/qualification/verify_dev.py`
- Modify `tests/journeys/operator/enterprise-service-browser.cjs`
- Modify `tools/locked-migrate/verify.py`
- Create `apps/operator/src/features/services/service-execution-checkpoint.test.cjs`
- Create `apps/operator/src/features/services/service-execution-checkpoint.ts`
- Create `apps/operator/src/features/services/service-request-navigation.ts`
- Create `apps/operator/src/features/services/use-service-execution.ts`
- Create `backend/database/migrations/00275_service_execution.sql`
- Create `backend/database/tests/service_execution.sql`
- Create `backend/internal/modules/logistics/services/service_execution.go`
- Create `backend/internal/modules/logistics/services/service_execution_test.go`
- Create `backend/internal/modules/logistics/services/service_projection.go`
- Create `backend/internal/modules/logistics/services/service_projection_test.go`
- Create `tests/journeys/contract/enterprise-services/Execution complete.request.yaml`
- Create `tests/journeys/contract/enterprise-services/Execution completion replay.request.yaml`
- Create `tests/journeys/contract/enterprise-services/Execution customer denied.request.yaml`
- Create `tests/journeys/contract/enterprise-services/Execution progress customer.request.yaml`
- Create `tests/journeys/contract/enterprise-services/Execution start after completion.request.yaml`
- Create `tests/journeys/contract/enterprise-services/Execution start replay.request.yaml`
- Create `tests/journeys/contract/enterprise-services/Execution start.request.yaml`
- Create `tests/journeys/contract/enterprise-services/Invalid projection denied.request.yaml`
- Create `tests/journeys/contract/enterprise-services/Legacy progress customer.request.yaml`
- Create `tests/journeys/enterprise-services/execution-customer-browser.cjs`
- Create `specs/310-service-execution/spec.md`
- Create `specs/310-service-execution/plan.md`
- Create `specs/310-service-execution/tasks.md`
- Create `specs/310-service-execution/analysis.md`
