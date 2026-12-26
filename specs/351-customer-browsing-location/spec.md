# Customer browsing location

## Outcome

The Customer header opens a location picker. Customers can reuse an active
saved address or choose a public service area for Store discovery. The
selected city and area remain visible when navigating between workspaces.

## Acceptance

- Guest users can select or clear a public service area without signing in.
- Signed-in Customers can select an active saved address. Selection does not
  modify the address, checkout destination, account or order.
- The Store filter uses the selected service area. Changing or clearing the
  filter updates the header, and unrelated filters preserve the selection.
- Private address labels are scoped to the current account and removed on
  logout. Failed and stale reads cannot expose another account's addresses.
- The picker provides accessible controls, loading, failure and retry states.
  Verify the Customer browser journey and shared app consumers.
