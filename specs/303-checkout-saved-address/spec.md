# Saved address selection at checkout

A Customer may explicitly select an owned saved address. The order retains
the selected address identity for operational arrival preferences. The server
checks the address, recipient, area and optional pin against the current owned
record before accepting a new order. Editing any destination field clears the
selection. A stale selection conflicts and can be reselected.

Order destination snapshots remain immutable. Deleting a saved address does
not change an existing order or permit another owner to access preferences.
Legacy and manually entered destinations remain supported.

Mark the default address in the selection list. If a refreshed owned address
changes or disappears, require reselection or an explicit switch to manual
entry before confirmation. Preserve the selected destination for review.
