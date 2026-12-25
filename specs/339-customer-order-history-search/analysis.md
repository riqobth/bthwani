# Consistency review

Commerce owns order history and applies identity scope before search and
pagination. Item titles come from the purchased snapshot. Search never changes
an order or grants access. The existing exact receipt lookup remains available.

Search terms are bounded. A failed read cannot appear as an empty result.
Changing the search resets the cursor and invalidates earlier responses.
