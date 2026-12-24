# Vehicle assignment and safety

Owners [#55](https://github.com/riqobth/bthwani/issues/55),
[#56](https://github.com/riqobth/bthwani/issues/56) and
[#57](https://github.com/riqobth/bthwani/issues/57).
The decisions in PRODUCT and owner audit items 54, 108 and 109 govern the
separation of Captain, vehicle, documents and safety decisions.

## Outcome

A Captain accepts a Store delivery, ride or parcel using the vehicle they
selected and the service's approved eligibility policy. The same Captain or
physical vehicle cannot acquire a second effective assignment. Participants can
see the captured vehicle and understand how to recover from a stale selection
or a safety block. Existing custody and financial obligations remain recoverable.

## Scope and decisions

1. Retain Store, Mobility and Logistics as owners of their respective task
   transitions, consent, custody, quotes and finance. Fulfillment owns the
   common reservation, vehicle safety hold and registry selection. Each owner
   calls the same reservation authority within its own transaction. The
   reservation identifies task kind and ID, assignment generation, Captain, vehicle ID,
   selection revision, identity revision and service policy version. Captured
   values remain immutable. A separate release records when and why the
   reservation ended. Enforce one active reservation per task, Captain and
   vehicle. Reassignment creates a new generation without changing history.
2. A new claim or accept submits vehicle ID, selection revision and identity
   revision as explicit intent. The server verifies current ownership, active
   Captain standing, availability, verified registry identity, current selection,
   applicable service policy and vehicle and legacy safety blocks. Existing
   owner checks for Store affiliation, fare/quote consent, expiry, service areas,
   self-assignment and finance still apply. Capture and reserve atomically.
3. A targeted Store offer captures the selected vehicle and revisions when
   issued. The Captain sees and confirms that same binding. Any changed
   selection, identity or eligibility makes the offer stale. Reject acceptance
   and let the Merchant reoffer to an eligible Captain or return to automatic
   distribution. For open offers, show the current selection before acceptance.
   Never silently substitute a vehicle after confirmation. An active
   reservation prevents identity-field edits to its vehicle, including through
   legacy writes. Preference changes may affect future offers only.
4. Release only when the owning task definitively ends or a permitted
   pre-custody decline or reoffer ends the assignment. Store authorization,
   pickup and delivery retain their existing financial and custody rules.
   Ride arrival and start retain the reservation. Parcel exception, retry,
   return in progress and unknown results retain it until the owner confirms
   delivered, returned or an authorized terminal resolution. No release from
   client timeout or a change of preference. A post-acceptance hold blocks new
   work and applicable pre-custody authorization while preserving lawful
   completion and recovery of existing custody.
5. A safety hold is scoped to a verified physical vehicle and requires a
   separately authorized safety decision, reason, return conditions and
   attributable release. Registry verification, legacy vehicle review,
   document review and safety release do not grant one another. Documents
   must be bound to the vehicle and identity revision. Service policy defines
   the required evidence and validity checks and the permitted vehicle types
   or classes. Publish immutable versions through the policy owner with
   explicit grants. No legal expiry interpretation, matrix, grant or commercial
   terms are seeded. A missing policy or unresolved evidence blocks new work.
6. Cut over all three new-assignment paths together. Before activation,
   reconcile active legacy tasks and person-bound holds using authorized
   evidence. Never infer a physical identity from a plate or a current
   vehicle. Keep ambiguous legacy assignments and holds visible and blocked
   until resolved through the old authority. Preserve old custody and financial
   recovery. Do not allow a legacy accept endpoint to bypass the common
   Captain fence after activation. No automatic production activation.
