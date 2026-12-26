# Enterprise service correspondence

> Retired by the owner decision of 2026-12-26. See
> [retirement scope](../346-retire-enterprise-services/spec.md).
> This specification remains as historical context.


[Communications #59](https://github.com/riqobth/bthwani/issues/59) owns
correspondence. [Logistics #57](https://github.com/riqobth/bthwani/issues/57)
owns the service request and its state. Product decision 68 requires the
Customer to follow correspondence within the request and the authorized
Operator to manage the work.

## Scope and behavior

1. The request's current owning Customer and an active authorized Operator
   can read its private plain-text messages. Check the current identity and
   authority on every read, send and replay. Conceal absent and inaccessible
   requests with the same 404 response. Never expose internal person IDs.
2. Send a trimmed text message of 1 to 1000 Unicode characters with a nonzero
   canonical UUID. The request, actor and role scope that key. Repeating the
   same key and body returns the original message. Reusing it with different
   text conflicts. New messages are allowed while requested, quoted, accepted
   or in progress. Closed requests retain authorized history. An identical
   previously committed send can still be replayed after closure.
3. Serialize sends with the request's state transitions. Store messages and
   their server timestamps in Logistics. The client receives the request ID
   with every message and validates the response against the requested scope.
   Read at most 50 messages in descending ID order with an exclusive cursor.
   Limit new sends to 120 per actor per rolling hour across requests and
   roles. Exact replays remain available at the limit.
4. Show the conversation in the existing Customer and Operator request
   details. Distinguish loading, empty, failed and denied reads. Hide stale
   private content on identity or request changes. Retain an uncertain
   command and its exact text only in memory for an explicit retry within the
   same authenticated session. After a restart, inspect history before
   sending again. Never put message text in persistent device storage.
5. This slice does not add attachments, voice, notifications, invoices,
   payments or external delivery. Those have separate owners and decisions.

## Reference decision

The existing BTHWANI [order conversation](../059-order-conversations/spec.md)
supplies scoped reads, bounded history and exact retry. The pinned
[Fleet-Ops OrderChat](https://github.com/fleetbase/fleetops/blob/a672cd15f38199ae8f32e392a54e08c24999613f/server/src/Support/OrderChat.php)
links a thread to an order and checks the participating organization and
dispatch roles. Its
[coverage](https://github.com/fleetbase/fleetops/blob/a672cd15f38199ae8f32e392a54e08c24999613f/server/tests/Coverage/OrdersDelivery/OrderChatCoverageTest.php)
includes reassignment and finished conversations. BTHWANI retains request
ownership and authorized history in Logistics. Its existing SQL identity
and state locks avoid a separate chat service, membership synchronization,
external sockets and copied code. A separate support case would introduce
an unrelated lifecycle. A dedicated messaging provider adds unapproved
disclosure and operational dependencies.

## Limits

Messages and retry identities remain in the request history. Retention and
deletion require an owner decision that preserves authorization and replay
semantics. Text is intentionally limited to one line without control
characters. Read pages reflect the current database state. A lost response
is recovered with the same key. Process restart loses the pending key, so the
actor must inspect history before sending again. No notification or delivery
guarantee is made.

## Acceptance

Verify role and ownership denial, revocation, closed history and exact replay,
conflicting intent, pagination, request binding, concurrent writes and
unknown responses in PostgreSQL, Go, the HTTP contract and both applications.
Exercise the real synthetic browser journey and inspect accessibility. Record
measured evidence and remaining limitations in #59 and #57.
