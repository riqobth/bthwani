# Return payment evidence types

## Outcome

Operator return evidence must reject malformed financial response fields before
displaying them. This advances #52 and #23 at the shared API client boundary.

## Design

Require literal strings for reason, condition and paymentState before checking
their allowed values. Preserve the existing journal relationship checks and
valid response shape. No database, HTTP contract or financial posting changes.

## Acceptance

Exercise the actual client operation with valid evidence, contradictory
journal facts, and arrays or objects supplied in place of enum strings.
Malformed responses must fail with the existing service error.

The regression test failed before the fix. The client suite and affected
type checks passed after the fix. This does not establish settlement or
release acceptance.
