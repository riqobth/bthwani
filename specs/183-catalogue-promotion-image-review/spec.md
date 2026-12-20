# Feature Specification: Catalogue promotion image review

## User scenarios

An Operator reviewing a Merchant's request to publish a private product can inspect each image included in the requested snapshot before approving publication. The Merchant's existing offers and stock remain unchanged.

## Functional requirements

- FR-001: Proposal reads expose the stored variant image fingerprints, including explicit absence, without including image bytes in the page.
- FR-002: The Operator review shows images only when their current fingerprints match the requested snapshot. Approval stays unavailable until all present images have loaded.
- FR-003: The catalogue owner rejects publication if the reviewed snapshot changed. The Operator can close and refresh the review or reject the request.

## Acceptance

- AC-001: A request without images can be reviewed without additional image requests.
- AC-002: A request with images displays the corresponding images before approval becomes available.
- AC-003: A changed image cannot be approved against the old snapshot. Store access and existing offers remain governed by the catalogue owner.

Issue [#24](https://github.com/riqobth/bthwani/issues/24).
