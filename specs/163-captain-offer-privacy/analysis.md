# Analysis

Both Captain list functions returned the full private record for every unassigned request. The owning domains already serialize assignment under row locks. Return a limited offer until assignment, then retain the existing full receipt for its assigned Captain. Area names come from the public geography catalog with an identifier fallback for older records.

## Verification

- PostgreSQL locked migration verification passed 276 checks, including private-field exclusion and assigned-Captain isolation for both domains.
- Focused mobility/logistics HTTP and Chrome qualification passed 46 checks. Browser journeys show area information before acceptance and exact details after assignment.
- Client tests reject offers containing private fields. Canonical contract validation, `check:live` and `check:fast` passed.
- Synthetic local accounts were used. Native device qualification remains open.
