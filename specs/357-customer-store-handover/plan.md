# Plan

Adapt the observed Tawseel Store delivery/pickup selector and address row
using BTHWANI controls and public Store availability. The [navigation plan](../349-marketplace-visual-navigation/plan.md)
records the Fleetbase and existing component decisions. Keep the choice in
the Store experience and pass it to the existing cart review. The domain
still validates every submitted choice. No new API or data is needed.

## Consistency analysis

The selector and invoice share one state. Availability derives from
`storeFulfillment`. The invoice continues to enforce pickup for free orders
and to validate delivery source and address. The synthetic preview has no
checkout command.
