# Scoped movement history

Use the existing Inventory stock and immutable movement IDs with its existing (stock_id, id) index. Keep one movement projection behind the current snapshot and the new read-only continuation in [OpenAPI](../../backend/contracts/http/openapi.json). Bind the cursor inside Inventory to the requested Store item and its stock; do not expose a separately callable unscoped projection. Compare decimal IDs without JavaScript number conversion.

Use the existing Merchant stock inspection and design-system buttons, alerts and Arabic labels. View one bounded page at a time and keep the original snapshot available through an explicit return. Refreshing the whole inspection starts at the newest page. No new app, access authority, stock writer or data backfill.
