# Feature Specification: Internal support escalation

## User Scenarios & Testing

### User Story 1 - Escalate a case (Priority: P1)

An active Operator records a reason for additional review of an open case. Operators can find escalated open cases and inspect the recorded reason and actor.

### Edge Cases

- A lost response can be retried with the same request identity.
- Concurrent conflicting escalations are rejected.
- Resolving a case removes it from the active escalation queue while preserving the record.

## Requirements

### Functional Requirements

- FR-001 Record one attributable internal escalation per case.
- FR-002 Enforce active Operator access and keep the reason private from Customers.
- FR-003 Return the same result on a matching retry and reject conflicting requests.
- FR-004 Filter the active queue by escalation without changing order or payment state.

## Success Criteria

### Measurable Outcomes

- SC-001 Concurrent retries produce one record.
- SC-002 Resolved cases retain the record and leave the active queue.
- SC-003 Authenticated Operator recovers a lost response.
