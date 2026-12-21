# Operator support context for an order

## Problem and scope

An Operator reviewing an order needs to find its support cases without searching the general queue. The order details drawer shows associated case summaries and opens the existing Support workspace for replies, escalation and resolution. Customer history and message bodies remain outside the order projection. An Operator may expand a case to read up to three recent public messages through the separately authorized Support contract. Verify the case belongs to the selected order before displaying any messages. Internal notes remain in Support.

## Design

Support owns the authorized query and all case actions. The drawer calls the typed Operator Support client with the selected order ID. The server checks the current Operator, filters cases before pagination and returns summaries. The client checks the returned order IDs. A case link opens the existing Support route. Closing or changing the order discards the drawer's pending read.

## Acceptance

- Extend the Operator Support queue with one optional exact `orderId` query parameter. Reject invalid or repeated occurrences.
- Preserve the state filter and exclusive `before` cursor, whose value is the last returned message ID. Sort by latest message ID descending. Message IDs are unique.
- Deny non-Operator sessions and return at most 50 cases per page. Keep filtered and unfiltered queries consistent for the same state and cursor.
- Show loading, empty, denied and failed states separately. Treat a concealed authorization denial as unavailable access.
- Verify database authorization, filtering, cursor behavior, API validation and navigation to the case workspace.

## Alternatives

Filtering the loaded general queue misses cases outside the current page. A separate endpoint would add another public route and client method. The filtered SQL function retains the same authorization and pagination semantics as the general queue, with parity tests guarding both paths. Extending the queue keeps writes in Support.

## Risks and limits

The server rechecks Operator access on each read. A mismatched response is rejected by the handler and client. Case subjects are user-entered text and remain visible only through the authorized Support read. The drawer does not retain results after closing or changing the order. New messages can move cases between cursor pages, so a fresh read is needed for current ordering.

The filtered query can use the order and message indexes, then sorts matching cases. Work still grows with the number of cases for one order. Check query plans with representative data before rollout. Revisit the query if scans or sorting cause unacceptable latency for the deployed workload. See [SECURITY](../../SECURITY.md) and [ARCHITECTURE](../../docs/ARCHITECTURE.md#intelligence-in-domain-owners).

## Case preview

Load messages only after an Operator expands a case. Show a retry state for a failed or mismatched read and an unavailable-access state for a denied read. Open the existing Support workspace for replies, notes, escalation and resolution. Discard pending results when the preview closes.
