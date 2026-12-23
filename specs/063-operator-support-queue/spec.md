# Feature Specification: Operator support queue filters

## User Scenarios & Testing

### User Story 1 - Find open and resolved cases (Priority: P1)

An active Operator filters the support inbox by current case state and pages through the filtered activity.

### Edge Cases

- Invalid or repeated filters are rejected.
- Suspended Operators cannot read the queue.
- The activity cursor remains exclusive within each filter.

## Requirements

### Functional Requirements

- FR-001 Support all, open and resolved queue views.
- FR-002 Filter on the server before applying the page limit.
- FR-003 Preserve the existing Operator authorization boundary and activity ordering.

## Success Criteria

### Measurable Outcomes

- SC-001 API tests verify state, cursor and authorization.
- SC-002 Authenticated Operator can switch filters in the browser.
- The queue opens on open cases by default. Other states remain available through
  the explicit filters.
