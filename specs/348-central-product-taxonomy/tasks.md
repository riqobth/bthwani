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

## Custom category icons

- [x] Add the authorized, validated, immutable icon library and category references.
- [x] Connect Operator upload, preview and reuse with Customer rendering.
- [x] Verify permissions, validation, concurrency, readback and Web journeys.

## Custom icon verification

- PostgreSQL migration qualification passed 675 checks before the new icon
  fixture was added to the runner. The icon SQL fixture and concurrent upload
  checks passed separately against a fresh isolated database.
- Go tests passed across the backend and development gateway. Client tests
  passed 536 checks. Live and fast checks and documentation tests passed.
- The saved Postman collection passed 11 requests and 17 assertions, including
  unauthorized access, invalid images, replay, preview and publication.
- The Web journey passed Operator upload, invalid-file recovery, reuse in a
  product category, image readback, Store assignment, Merchant requests and
  Customer rendering. Customer, Merchant and Operator Web builds and local
  runtime checks passed. Native device acceptance was not run.
- The main executor reviewed the source, contracts, SQL and integrated journey.
  An independent Goldfish review and external CodeRabbit review were unavailable
  under the session's delegation and private-source restrictions.

## Operator catalogue workspace

- [x] Require an active category in atomic, replay-safe Operator product creation.
- [x] Show category paths and organize catalogue functions in four tabs.
- [x] Connect category-aware CSV import and verify permissions and Web journeys.

The shared catalogue browser exercises per-row categories, lost creation
responses, and the Merchant proposal and offer workflows. The platform category
browser exercises Operator management, Merchant requests and Customer discovery.
The catalogue product contract passed eight Postman cases with twelve assertions.
The client suite passed 539 tests. The PostgreSQL fixture verifies permissions,
classification and stale variants. Concurrent creation returns one receipt.
The full isolated migration qualification passed 680 checks. The shared
catalogue journey passed 34 checks, including the saved product-category
contract with ten requests and 24 assertions. Its stale-assignment case uses
a valid category to exercise the revision conflict.

CSV import runs in the open Operator workspace. When the page is reloaded, the
operator can import the same file again and review already existing identities.
An independent review was unavailable in this single-executor session.
