# Tasks

- [x] Extend category ownership and enforce new-offer classification.
- [x] Expose the active category tree and update generated contracts.
- [x] Connect Operator tree management and Merchant proposal selection.
- [x] Connect Customer category browsing and remove superseded controls.
- [x] Connect discovery categories, Store assignment and independent destinations.
- [x] Add searchable management, icon previews and suggestions, visibility
  confirmation and atomic ordering.
- [x] Verify database invariants and affected application journeys.

## Verification

- Isolated PostgreSQL migration qualification passed 675 checks, including
  concurrent category retirement, authorization, stale ordering and readback.
- The Web platform-category journey passed 11 checks. It covered Operator
  creation, rename, ordering, visibility and assignment, Merchant requests,
  Operator approval and Customer discovery.
- Client tests passed 535 checks. Local live and fast checks, documentation
  checks, Customer, Merchant and Operator Web builds and local runtime checks
  passed.
- Captain behavior was unchanged. Native device acceptance was not run for
  this Web and shared-contract change.
- An independent Goldfish review was unavailable because the session permits
  only the main executor. Source, contract, SQL and integration review were
  performed by the main executor. External CodeRabbit review was not authorized
  for private source.
