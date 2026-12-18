# Feature Specification: Support notification history

## User Scenarios & Testing

### User Story 1 - Revisit a read update (Priority: P1)

A Customer opens support notification history, distinguishes read and unread entries, and opens the associated case.

### Edge Cases

- History includes read and unread entries without changing their state.
- Other Customers cannot see entries.
- Older pages use an exclusive cursor and remain bounded.

## Requirements

### Functional Requirements

- FR-001 Return the owning Customer's notification history newest first.
- FR-002 Include read state and at most 50 entries per page.
- FR-003 Open the authorized case and acknowledge the entry idempotently.

### Key Entities

A history entry extends the existing notification with its read state.

## Success Criteria

### Measurable Outcomes

- SC-001 Acknowledged entries remain visible in history.
- SC-002 Scoped pagination excludes the cursor and other identities.
- SC-003 An authenticated Customer can reopen a read entry.
