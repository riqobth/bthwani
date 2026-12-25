# Merchant order attention

## Outcome

The Merchant can open the oldest actionable orders across the selected Store,
including orders outside the current history page. Each suggestion explains the
recorded reason and opens the existing order workspace. No order is changed by
reading or navigating.

## Acceptance

- Read only the selected Store under the current Merchant grant. Denied and
  unavailable reads remain distinct from an empty queue.
- Prioritize pending acceptance, assigned-captain custody checks, unacknowledged
  delivery reports, pending return inspections, preparation, pickup and dispatch
  review. Within each reason, show the oldest order ID first.
- Return at most five orders and indicate when more exist. Exclude routine
  history and work waiting only on another actor.
- Open the exact order through the existing lookup and retain all existing
  transition checks. Refresh after work changes and discard stale reads when
  the Store or session changes.
- Verify the domain projection, scoped HTTP/client behavior and the rendered
  Merchant journey with older actionable orders, denial and recovery.
