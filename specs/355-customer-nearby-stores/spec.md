# Nearby Stores

Customers can order marketplace results by approximate straight-line distance
from an explicitly chosen location. Store owners can explicitly publish or remove the
location of the Store's public address. The point is public on direct Store
reads, independently of marketplace consent and search indexing.

## Acceptance

- A Store owner with an active grant can explicitly publish coordinates for
  the published Store address, review the address before publishing, and
  remove the coordinates. The public location is absent by default and
  unavailable for unpublished or suspended Stores.
- The command includes the reviewed profile revision and the point revision.
  A profile change invalidates the point. Repeating an uncertain save with
  the same revisions and values is safe. An intervening change requires reloading.
- A Customer can choose a saved address with coordinates or explicitly request
  device location. Denial, lack of coordinates and errors leave normal
  browsing usable. No device or Customer coordinates are sent to the server
  for sorting. Private selections and pending device requests are cleared on
  account changes or a new choice. Late results are discarded. Coordinates
  remain in memory and never enter URLs, logs or analytics. Saved addresses
  are revalidated against the current account’s authorized address list.
- Show approximate straight-line distance and sort known distances first with
  stable ties. Missing Store locations sort last. Preserve search, filters and
  pagination behavior. Do not imply travel time or delivery eligibility.
- Merchant and Customer Web journeys, domain authorization, concurrency,
  public projection and recovery are verified. Operator can inspect the
  published location alongside the Store address.
