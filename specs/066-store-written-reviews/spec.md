# Feature Specification: Moderated Store reviews

## User Scenarios & Testing

### User Story 1 - Submit a written review (Priority: P1)

A Customer with a rated completed order may submit an optional text review after seeing the public visibility notice.

### User Story 2 - Moderate and read a review (Priority: P1)

An active Operator reviews pending text and records a publication or rejection decision. Visitors can read only published reviews.

### Edge Cases

- Foreign Customers cannot read or submit a review.
- Matching retries preserve the original submission or decision.
- Conflicting submissions and decisions are rejected.
- Public results omit order and Customer identifiers.

## Requirements

### Functional Requirements

- FR-001 Require an existing eligible Store rating.
- FR-002 Keep submitted text private until an Operator publishes it.
- FR-003 Record the Operator decision and internal reason.
- FR-004 Provide bounded, exclusive pagination for pending and published reviews.

## Success Criteria

### Measurable Outcomes

- SC-001 Authenticated Customer and Operator recover lost responses.
- SC-002 Public reads contain only published text and anonymous score.
- SC-003 Authorization, conflicting decisions and migration privileges are verified.
