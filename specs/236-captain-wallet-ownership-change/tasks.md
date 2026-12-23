# Tasks

- [x] Extend Finance ownership to active Captains with shared global identities.
- [x] Implement scoped HTTP contracts, provider proof review and recovery.
- [x] Integrate Captain account and Operator Finance journeys.
- [x] Verify permissions, suspension, concurrency, history and ledger invariants.
- [x] Record integrated evidence and remaining payout scope at #23.


## Evidence

The locked migration qualification passed 443 checks in approximately
304 seconds. It covers active admission, suspension during a request,
cross-role identities and proof expiry under contention. Reciprocal Customer
and Captain reviews committed while both beneficiary rows were locked.
A separate local review covered Go, OpenAPI, client and UI integration.

The isolated Captain Chrome journey passed 27 checks in approximately
39 seconds, including lost responses, recovery, approval and rejection.
Postman passed 6 cases and 24 assertions. Cleanup was verified. Merchant
and Customer browser regressions passed 27 and 55 checks respectively.
The accumulated branch check passed in approximately 37 seconds.
Times for the standalone runs are measured from log timestamps.

Hosted CodeRabbit review was unavailable for private source without disclosure
authorization. Real provider activation and payout execution remain open.
