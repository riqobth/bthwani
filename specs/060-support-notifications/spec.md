# Feature Specification: Customer support notifications

## User Scenarios & Testing

### User Story 1 - Review support updates (Priority: P1)

A Customer opens support and sees unread replies and resolutions for their own cases. Opening an update shows the case and acknowledges the notification.

### Edge Cases

- Internal Operator notes never create Customer notifications.
- Retried replies and resolutions create no duplicate notifications.
- A failed acknowledgement leaves the notification available for retry.

## Requirements

### Functional Requirements

- FR-001 Record public Operator replies and case resolutions transactionally.
- FR-002 Restrict notification reads and acknowledgements to the owning Customer.
- FR-003 Return at most 50 unread notifications per page in descending ID order using an exclusive cursor.
- FR-004 Acknowledge individual notifications idempotently without changing case or order state.

### Key Entities

A notification identifies a case, event kind and creation time. Read state remains private.

## Success Criteria

### Measurable Outcomes

- SC-001 Concurrent reply retries and resolution retries each produce one notification.
- SC-002 Other identities and internal notes never appear in Customer results.
- SC-003 The authenticated Customer can open an update and retry acknowledgement safely.
