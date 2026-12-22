# Tasks

- [x] Bound the number of revocations and fail closed on new starts.
- [x] Preserve the current session when an older session stops.
- [x] Verify the bound and seeded failure in disposable PostgreSQL.

The focused PostgreSQL qualification passed, and removing the bound in a
disposable migration copy caused the fixture to fail. `check:live` passed.
