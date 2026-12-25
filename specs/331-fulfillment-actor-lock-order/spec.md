# Fulfillment actor lock order

## Outcome

An order checkout replay can run alongside the Customer's delivery request or
receipt without deadlocking. The original order, delivery event and payment
remain attributable to the same actors.

## Cause and scope

Checkout locks the Customer's Person before locking the order. Fulfillment
locks the order before inserting an event whose actor foreign key needs a
Person key-share lock. Concurrent replay can therefore wait on fulfillment
while fulfillment waits on the Person. The same pattern exists in the offer
and reoffer writers. Acquire the actor's key-share lock before the order in
each event writer. Preserve the vehicle gate, identity and order checks.

## Reference decision

The read-only Fleetbase-derived platform at
`e67d253d2bb9fdf81c69d75800c54e8c1049168d` and FleetOps at
`a672cd15f38199ae8f32e392a54e08c24999613f` use
`server/src/Orchestration/Engines/DriverAssignmentEngine.php` for candidate
selection. Its scoring does not establish this PostgreSQL lock order.
Retain BTHWANI's transaction, eligibility checks and actor foreign key.
Taking the existing Person lock before the order avoids serializing
unrelated orders.

## Acceptance

Use real PostgreSQL sessions and a controlled event gate to exercise both
orders of checkout replay against delivery request, receipt, targeted offer,
automatic reoffer and claim. Both commands must commit, with one event
attributed to the correct actor and unchanged order, attempt, hold and
posting evidence. Verify the activated vehicle and legacy paths, and retain
the existing assignment and checkout checks. Measure the focused run and
record remaining scope in #55 and #52.
