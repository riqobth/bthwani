# Consistency analysis

Checkout takes a Person update lock before reading the order. The event
foreign key takes a Person key-share lock. Taking that lock after the order
created a cycle. Receipt also locks the order in the public `act` function
before entering the transition owner. Both entry points now follow the same
order.

The original function bodies and grants remain in force. The migration takes
the actor lock before the order in each event writer. Vehicle activation,
eligibility, proof checks, revision checks and payment rules retain their
existing owners.

The FleetOps assignment engine provides candidate selection and scoring. Its
matching rules do not define BTHWANI's PostgreSQL transaction protocol.
No reference code is imported.

The disposable PostgreSQL check gates each event, runs checkout and
fulfillment in both orders, and compares the actor, order items, payment
attempt, hold and postings. A separate rolled back fixture uses the runtime
role with an activated vehicle policy and exercises offer, reoffer, claim,
authorization, pickup and receipt.

The check covers the specified interleavings. It does not establish
throughput or every possible concurrent schedule. Other fulfillment and
Commerce acceptance remains tracked in #55 and #52.

The focused run passed the activated vehicle fixture and ten concurrent
interleavings in 22.8 seconds. The receipt case with checkout first holds the Person
lock before checkout takes the order, which detects the early receipt lock.
The existing full migration suite passed
652 checks in 518.3 seconds. The added vehicle fixture and expanded
interleavings were run separately against the current migration after the
full suite started. Both `check:live` and `check:fast` passed.

The independent implementation review found missing evidence comparisons
and missing activated vehicle and offer coverage. The focused checks now
include those cases. The bounded mutation check caught all four removals
of actor locks. An earlier version missed the receipt lock removal. The
new interleaving exposed that gap. The verification ledger and report
retain the result.

Spec Kit initialization was isolated from the product. Native device
acceptance is outside this backend change. CodeRabbit was not given
unpublished source.
