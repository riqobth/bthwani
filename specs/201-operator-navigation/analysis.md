# Analysis

The existing menu expands every group and search only covers section labels and pending stores. Coupon read failures render a table with an empty message alongside the warning. Existing campaign and submission APIs already enforce Operator access. Pins are navigation preferences and cannot grant access. Results must be discarded on query or authentication changes. Record lookup is limited to the existing authorized datasets. Order, captain and settlement search need separate owner-backed queries.

## Tool evidence

Spec Kit was initialized with the Codex integration in a disposable directory. Its specification, plan and tasks were adapted to the existing repository.

Graphify extracted the scoped navigation and marketing source on a disposable copy without external labeling. The graph contained 28 nodes and 31 edges before the changes.

EGM reviewed the specification and implementation in five stages. Findings and resolutions are in `reviews/`.

100x verified the bounded navigation membership property using the repository test and sampled mutations. The mutation report and failing example are in `verify/`. Browser checks cover behavior outside that property.

## Verification

- `pnpm run check:live` passed, including affected type checking and client tests.
- Operator Vite build passed. The existing large-chunk warning remains.
- The navigation browser journey passed against both live sources and the built app with the synthetic preview account. It covered desktop and compact navigation, pin persistence, filtered campaign links, search request reuse, campaign and queue failures, retry, 403 and 401.
- `100x verify` passed the bounded group membership check. The sampled mutation run caught 12 of 12 planted defects, with seed 1. This does not prove all possible defects.
