# Customer city browsing

Customers can choose a delivery city from the location picker and browse Stores
covering any active service area in that city. They can narrow the selection
to an area, reuse a saved address, or clear it.

## Acceptance

- Show only cities represented by active public service areas, without asking
  for device location or inventing city coverage.
- A city selection includes Stores with active delivery coverage in that city.
  A selected area narrows results to that area. Other filters remain usable.
- The header and filter controls reflect the same selection. Switching city,
  area, or saved address and clearing filters keeps them in sync.
- City selection never changes a saved address, checkout destination or order.
  Private address labels remain scoped to the verified account.
- Verify city and area matching, empty and failed reads, retry, and browser
  navigation with fictional data.
