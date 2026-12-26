# Enterprise service execution

> Retired by the owner decision of 2026-12-26. See
> [retirement scope](../346-retire-enterprise-services/spec.md).
> This specification remains as historical context.


Owner [#57](https://github.com/riqobth/bthwani/issues/57), Logistics. Product decisions 68 and 69 require the Customer to follow execution of the accepted service and preserve the accepted quote. Coordinate communications with [#59](https://github.com/riqobth/bthwani/issues/59) and financial effects with [#23](https://github.com/riqobth/bthwani/issues/23).

## Scope

An authorized Operator records when an accepted service starts and when its execution is completed. The owning Customer can follow the recorded progress in the existing enterprise request detail. The record attests to an Operator's action. It does not establish independent proof of physical work.

## Requirements

1. Only an active authorized Operator can record execution. The Customer can read their own request and its progress. Other Customers, inactive Operators and unauthenticated callers cannot read or write protected data. Check current authorization before every write and replay.
2. The only execution transitions are `accepted → in_progress` through `start` and `in_progress → completed` through `complete`. A quote acceptance never starts execution. Reject other transitions, stale revisions and cancellation after acceptance.
3. Preserve the accepted quote revision, amount, currency, scope, policy and document binding through both transitions. A quote must be valid at acceptance. Expiry after acceptance does not change the accepted commitment or prevent progress recording.
4. Each command supplies the request ID, expected request revision, action and a globally unique nonzero command UUID. Serialize the command key and request row. Insert the immutable event and advance the request revision once in the same transaction. Record the acting Operator, original intent, resulting revision and server timestamp.
5. The same authorized actor may retry the identical command UUID and intent after a timeout, including after later progress. Return the original event and current request without another write. Reuse with changed intent or a different actor conflicts. Different commands racing for the same revision can commit only one transition.
6. Expose the current status and recorded start and completion timestamps in the scoped request projection. Customer views omit Operator identity and command identifiers. Operator views show only actions valid for the current state. A write with unknown outcome retains its original command and offers an identical retry after authorized readback. State alone cannot prove which Operator issued the command.
7. Execution creates no dispatch, Captain assignment, message, invoice, payment, financial posting or external provider call. Accepted cancellation, corrections and service-specific fulfillment requirements remain separate decisions and workflows.
8. Retrying the Customer's original quote acceptance after execution has progressed returns the current request if the accepted quote revision matches. It never accepts a different quote or creates another commitment.
9. Quote issuance, document replacement, acceptance, cancellation and execution lock the same request row before checking its revision and state. Read quoted and accepted documents from the quote's recorded document IDs. Reject new document inserts after acceptance and preserve the accepted request snapshot.
10. Existing clients omit `X-BTHWANI-Service-Projection` and receive the original 18-field request projection. For those clients, execution states remain accepted commitments. Clients sending `2` receive execution states and timestamps. Reject invalid or repeated values before writing. The execution endpoint always returns the new receipt.
11. Bind saved Operator commands to the verified account. Recheck identity before sending or recovering a command. Discard late responses after a session or workspace change. Keep commands from different accounts isolated and require an explicit retry after an uncertain result.

## Command contract

The Operator posts `{commandId, revision, action}` to `/operator/logistics/service-requests/{id}/execution`. A successful response contains `{request, event}`, where `request` is the current scoped request and `event` is the original action, resulting revision, accepted quote revision and occurrence time. The request projection exposes nullable execution start and completion timestamps. Command identifiers and Operator identity remain in protected storage.

Invalid input returns 400, missing authentication 401, an unauthorized role 403, an inaccessible or absent request 404, and a state, revision or command conflict 409. An unavailable result remains recoverable through the same command.

## Reference decision

The existing [enterprise request](../308-enterprise-service-requests/spec.md) owns quote acceptance, private documents and customer scope. The pinned [Fleet-Ops Order](https://github.com/fleetbase/fleetops/blob/a672cd15f38199ae8f32e392a54e08c24999613f/server/src/Models/Order.php) records dispatch and completion activities and emits downstream notifications. Its [ServiceQuote](https://github.com/fleetbase/fleetops/blob/a672cd15f38199ae8f32e392a54e08c24999613f/server/src/Models/ServiceQuote.php) resolves quote context. BTHWANI adapts the explicit progress record within its own Logistics authority. It does not import Fleet-Ops dispatch, purchase or notification behavior. The [Customer Portal quote controller](https://github.com/samriqobth/customer-portal/blob/13d0e941197d003d4e894e93f41fdb41a0cd67c7/server/src/Http/Controllers/Internal/v1/ServiceQuoteController.php) delegates quoting and scopes account access. The [Ledger invoice service](https://github.com/fleetbase/ledger/blob/c1c79e1ae4bd7d4a8cd2eaf3abfa144e70e8c31a/server/src/Services/InvoiceService.php) is a separate financial responsibility and is outside this slice.

## Alternatives considered

Status and timestamps alone would simplify storage but cannot establish which Operator command committed after a lost response. A separate execution aggregate would introduce another owner and synchronization for two transitions that depend on the accepted quote. An immutable event in the existing Logistics authority records the command and preserves transactional readback.

## Risks and limits

The global command index grows with execution history. Retain events for replay and audit until a retention decision can preserve both guarantees. Execution locks the active Operator and identity first, then the command key, then the request. Other writes lock their actor and request before changing the quote or documents. Concurrent retries and hash collisions can cause waits. The API bounds requests with a six-second context deadline. Direct database callers need their own statement or lock timeout. Deadlocks, timeouts and outages can leave the result unknown. The client retains the original command for explicit retry after account verification. An Operator attestation does not independently prove physical fulfillment.

## Acceptance

- PostgreSQL verifies authorization, immutable events and accepted snapshots, valid and invalid transitions, concurrent commands, replay after later progress and durable readback.
- Go and OpenAPI verify strict command validation, response shape, conflict and denial mapping. The client validates the projection and original event receipt.
- Operator and Customer complete the real synthetic journey, including interrupted responses and account switching. Customer readback reflects recorded progress without private actor data.
- Verify that execution creates no financial, dispatch or communications effects. Record the exact candidate, tests and remaining limitations at #57.
