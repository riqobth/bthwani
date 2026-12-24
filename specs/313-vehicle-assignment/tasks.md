# Assignment tasks

## 1. Establish authority and contracts

- [ ] Confirm the policy and safety grant owners and exact evidence schemas
  with #55, #56 and #57. Do not seed production grants or rules.
- [x] Define database migration, revisioned command receipts, active uniqueness
  and immutable binding history. Qualify privileges and replay.
- [x] Add shared database tests for simultaneous claims, selection changes,
  identity edits, holds, policy publication and unauthorized access.

## 2. Implement service integrations

- [x] Adapt Store claim, targeted offer and pre-custody recovery in the owning
  transition. Preserve COD reservation and release, order revisions and events.
- [x] Adapt ride accept and terminal completion in Mobility. Preserve fare
  approval, service areas, availability and existing custody.
- [x] Adapt parcel accept, terminal confirmation and authorized resolution in
  Logistics. Keep exception and retry reservations active.
- [x] Add shared guards covering legacy/direct write paths and the coordinated
  activation fence. Verify concurrent claims across all three owners.

## 3. Deliver and verify

- [x] Add typed HTTP and client contracts for explicit vehicle confirmation,
  targeted offer snapshots, safety actions, policy and recovery.
- [ ] Verify Captain and Operator journeys, Merchant targeted offers and
  Customer task readback, including stale selection and accessibility.
- [x] Test legacy inventory, ambiguous holds, existing overlapping custody,
  unknown outcomes, retry, authorization revocation and forward recovery.
- [ ] Record reference decision and integrated evidence in #55, #56 and #57.
  Keep activation and outstanding policy decisions open until authorized.
