# Feature Specification: Eligible Store ratings

## User Scenarios & Testing

### User Story 1 - Rate a completed order (Priority: P1)

The ordering Customer can record a Store score from one to five on a completed order. Store visitors see the aggregate count and average.

### Edge Cases

- An incomplete or foreign order cannot be rated.
- Identical retries return the recorded score. A different score conflicts.
- Public summaries contain no Customer or order identifiers.
- Unpublished Stores have no public rating endpoint.

## Requirements

### Functional Requirements

- FR-001 Enforce ownership and completed status at the write boundary.
- FR-002 Store one immutable score per order.
- FR-003 Expose only count and total for published Stores.
- FR-004 Confirm the irreversible score and support retry after an uncertain response.

## Success Criteria

### Measurable Outcomes

- SC-001 Concurrent identical submissions create one score.
- SC-002 Unauthorized and conflicting requests fail.
- SC-003 An authenticated Customer can recover a lost response.
