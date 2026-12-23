# Tasks

- [x] Fence stopped and displaced session IDs under the order lock.
- [x] Persist and recover native session intent without uploading during stop.
- [x] Verify SQL ordering, scoped cleanup and injected lifecycle failures.
- [ ] Verify physical Android and iOS background collection, restart and logout.

## Evidence

The isolated migration qualification passed in 247.7 seconds. Removing
displaced-session revocation caused the SQL fixture to fail. `check:live` and
the runtime journey selector tests passed. Captain Android and iOS JavaScript
exports passed. Physical background execution remains unverified.

The native coordinator is also exercised with a simulated device and API for
lost starts, offline stops, account changes, restart, changed origins and
unavailable secure storage. These tests do not establish OS background behavior.

Revocation records are retained for the delivery lifetime. An authorized
Captain can create multiple scoped revocations during an active delivery.
Review rate controls before production activation.
