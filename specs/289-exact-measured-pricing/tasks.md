# Tasks

- [x] Share exact measured-price calculation across Catalogue creation and client validation.
- [x] Preserve fixed-pack creation, immutable stock identity and existing checkout semantics.
- [x] Complete locked migration qualification and record results.

Live and fast checks passed. All four Web builds passed in approximately
10 seconds. Shared Catalogue Chrome qualification passed 11 checks in
approximately 56 seconds, including measured pack creation. The locked
PostgreSQL verifier passed 562 checks in approximately 375 seconds. Its first
run exposed a misplaced verifier stage, which was corrected before the
successful run. Cleanup was verified.

Variable fulfillment remains open with #24, #52 and #23. This increment does
not change the payment or stock model. The design review found blockers
documented in the proposal. Native device acceptance remains unverified.
