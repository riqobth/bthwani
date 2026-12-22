# Tasks

- [x] Define and test scoped replacement, expiry guards and replay.
- [x] Implement forward migration and contract changes.
- [x] Integrate Merchant confirmation and recovery.
- [x] Verify PostgreSQL concurrency, HTTP, Postman and Chrome recovery.
- [x] Record evidence in #24 and #52.

Verification covers insufficient tracked stock, foreign access, custody,
historical release, identical concurrent retries, and readback after a lost
response. The browser qualification passed 28 checks. Postman passed three
requests and 12 assertions. Native devices remain unverified.
