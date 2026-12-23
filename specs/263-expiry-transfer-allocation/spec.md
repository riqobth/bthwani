# Expiry-aware transfer allocation

Inventory transfers and shipment dispatches prioritize eligible lots by expiry
and untracked saleable quantities before moving expired lots. Expired stock
may still be physically transferred for reconciliation and remains unavailable for sale at the destination.
Untracked quantities retain their existing interpretation. No historical
allocation is rewritten.
