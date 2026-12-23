# Tasks

- [x] Extend Finance binding ownership to the active Merchant account while preserving Customer history.
- [x] Implement scoped request, recovery and authorized review with synthetic provider proof.
- [x] Integrate Merchant account and Operator Finance journeys with explicit review and recovery.
- [x] Verify role isolation, revocation, concurrency, historical bindings and unchanged balances.
- [x] Verify affected contracts and real browser journeys, then record evidence and remaining scope at #23.


## Evidence

The final locked migration qualification passed 443 checks in approximately
304 seconds, including v211, suspension during a request, proof expiry during
ownership contention and cleanup. The original v211 qualification passed
439 checks before the lock refinement in v212.

The refreshed Merchant browser journey passed 27 checks. Postman passed
6 cases and 24 assertions. The Customer regression passed 55 checks with
6 Postman cases and 24 assertions. The combined browser run took 57.22 seconds
and verified cleanup. The accumulated branch check passed in approximately
37 seconds, measured from log timestamps.

Local review covered ownership, permissions and concurrency. The final
migration uses a person lock compatible with reviewer foreign keys while
serializing changes for the same owner. Hosted CodeRabbit review was unavailable
for private source without disclosure authorization. Real provider activation
and payout execution remain open.
