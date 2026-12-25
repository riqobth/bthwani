# Consistency review

Commerce owns the order and follow-up facts. The read uses the same current
Store authorization as the existing order workspace. It does not acknowledge a
report, inspect a return, assign a Captain or transition an order. Navigation
rechecks access and current order state. Existing history pagination is unchanged.

The priority is a deterministic operational ordering of current facts, not a
prediction. Unknown or denied reads cannot be presented as no work. A bounded
result indicates additional work without loading the entire order history.
