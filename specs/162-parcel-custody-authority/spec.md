# Parcel custody authority

## Requirements
- FR-001 Operators may quote or cancel unassigned requested and quoted parcels.
- FR-002 Only quoted parcels may be accepted. The assigned Captain transitions them through pickup and delivery.
- FR-003 Quotes cannot change after assignment. Reject stale writes without changing the record.
- FR-004 Preserve historical records and show assigned parcels read-only to Operators.

## Acceptance
- AC-001 Exercise direct database and HTTP attempts to bypass custody, including concurrent assignment.
- AC-002 Verify quote, cancellation and Captain transitions in the affected browser journeys.
