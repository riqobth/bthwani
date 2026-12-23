# Tasks

- [x] Share the listing predicate and expose an owner-scoped preview.
- [x] Add the branch editor preview.
- [x] Verify SQL, HTTP and browser behavior.

Evidence includes 544 isolated migration checks, 510 runtime checks, 34 focused
Chrome and HTTP checks, three web builds, canonical OpenAPI validation and
successful live and fast checks. The sampled client property caught 4/4 planted
defects after adding a missing type validation case. SQL verifies private
addresses, disabled pickup, inactive geography, authorization and no writes.
Native rendering remains unverified.
