# Tasks

- [x] Implement scoped proof and forward migration.
- [x] Integrate HTTP and role clients.
- [x] Verify SQL, API and browser acceptance.

The isolated migration verifier covers the v191 in-transit backfill,
scoped access, wrong-code throttling, replay and the v193 explicit revision
guard. See the owning issue for the final check count. The
mobility/logistics PostgreSQL/API/Chrome journey passed 71 HTTP checks and
browser assertions, including a lost confirmation response. Two concurrent
HTTP confirmations returned the same durable revision.

Android physical-device testing displayed the code in Captain, entered it in
Customer and confirmed the durable delivered state. A private backup of the
local synthetic preview was restored in an isolated database before its v192
activation. Android/iOS Expo exports passed. iOS runtime interaction remains
unverified. No production activation or publication was performed.
