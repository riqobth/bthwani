# Feature Specification: Catalogue proposal barcode links

## User scenario

An Operator links a Merchant's proposal to an existing Catalogue variant. A supplied GTIN must agree with the selected variant so the submitted identifier remains associated with the approved identity.

## Functional requirements

- FR-001: Reject links when a nonempty proposed GTIN differs from the selected variant's GTIN, including when the variant has no GTIN.
- FR-002: Show incompatible candidates as unavailable in Operator review.
- FR-003: Preserve explicit matching and replay of an already approved link.

## Acceptance

- AC-001: A conflicting or missing candidate GTIN leaves the proposal pending.
- AC-002: A matching candidate can be linked and the decision can be retried.
- AC-003: The browser shows the conflict before the Operator attempts the link.

Issue [#24](https://github.com/riqobth/bthwani/issues/24).
