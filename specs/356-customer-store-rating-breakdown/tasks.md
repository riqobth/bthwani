# Tasks

- [x] T001 Test published, empty and unpublished rating aggregates and permissions.
- [x] T002 Extend the discovery aggregate and validate the canonical HTTP contract.
- [x] T003 Render the accessible Customer rating dialog and retain published reviews.
- [x] T004 Verify SQL, HTTP, Customer Web and relevant Operator readback.
- [x] T005 Record evidence and remaining acceptance in issue #29.

## Verification

The isolated SQL fixture covers published, empty and draft Stores and denies
direct rating-table access. Go tests reject inconsistent aggregates. Customer
and Operator Web exports passed. The focused after-delivery-review journey
passed 36 checks, including the Customer dialog, keyboard dismissal, public
reviews and Operator moderation. `check:live` and `check:fast` passed.
Native device behavior and visual parity with the competitor remain unverified.
