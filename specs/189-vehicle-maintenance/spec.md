# Vehicle maintenance records

## Scenario
An authorized Operator records completed maintenance for a registered Captain vehicle and retrieves the historical record after vehicle details change.

## Requirements
- Keep maintenance separate from inspections, document verification and dispatch eligibility.
- Capture the vehicle revision and identifying snapshot at recording time.
- Require a completion date, category and description. Reject future dates in the product timezone.
- Authorize active Operators at the owning database boundary.
- Replay the same request without duplication and reject conflicting intent or stale vehicle revisions.
- Preserve history and paginate it without exposing direct table access.

## Acceptance
PostgreSQL verifies authorization, replay, revision conflicts and historical snapshots. The Operator UI confirms the selected vehicle and shows recorded history.
