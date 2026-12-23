# Tasks

- [x] Define the cash signal and reuse the existing verified qualification.
- [x] Bind confirmation to the reviewed request and enforce it at order creation.
- [x] Show an accessible Customer confirmation and invalidate changed reviews.
- [x] Verify database, contract and browser evidence on the candidate.
- [x] Record remaining exceptional review and appeal at #52.

## Evidence

The earlier full locked migration run passed 428 checks in 289.743 seconds.
A focused PostgreSQL fixture verified concurrent guarded and direct requests
return one order without deadlock. The updated verifier includes this case.
The updated full verifier passed as part of 433 checks in 280.786 seconds.

The isolated Chrome platform cash journey passed 31 checks in 32 seconds.
It covered changed details, unavailable qualification, unconfirmed denial,
changed-price rollback, replay and cash custody. The local review corrected
legacy SQL access and lock ordering. The account threshold was tested with
three real synthetic settlements.

The full checkout browser also passed the changed sibling offer scenario.
An ad hoc run subsequently stopped at the local development stage because
BTHWANI_PNPM was unset. The isolated platform cash journey passed 31 checks
in 26.090 seconds on the current candidate.
