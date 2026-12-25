# Plan

## Reference decision

Fleetbase Storefront revision
`1b6c0b07a850e8253ec6609632b9af8165a0c3f5`,
`server/src/Support/Inventory.php`, keeps tracked physical stock and
reservations with the inventory owner. Its checkout reservation flow does not
establish a demand forecast. Retain BTHWANI's scoped Store performance and
catalogue stock owners. The existing manual stock list is the fallback.
No reference code is imported.

## Implementation

1. Read the existing performance and scoped current catalogue in one SQL
   statement. Reuse the catalogue attention rule in the server.
2. Return the performance and ordered suggestions through a new read-only
   contract, preserving the old performance response.
3. Render the reasons and existing stock action in Merchant. Validate account,
   Store, period and response scope in the client.
4. Test permissions, changed offers, ordering, real HTTP and browser behavior.
