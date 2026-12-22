# Design, structural and style review

Fresh reviewers identified missing alternatives, risk mitigations, explicit
owner boundaries and numeric bounds. The specification and plan now record
these. Consumption terminology and repeated history rules were consolidated.

The design critic identified that A to B to A could preserve displayed
quantities while invalidating the review. Migration 228 adds the unit epoch
to the evidence projection and the Merchant compares it before prefill.
Migration 227 had already been applied to the persistent synthetic preview,
so the correction preserves its applied history.
