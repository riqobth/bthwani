# Consistency review

Commerce and Fulfillment own the recorded order and delivery stages. The
existing Operator authorization applies to this read. An expired offer is
derived from the recorded expiry, and creation time only ranks the orders.
The read does not assign a Captain or infer why an offer expired.

The existing monitor remains the authority for opening and changing an order.
A bounded result indicates additional work. The filtered monitor retains
its own pagination. A failed or denied read cannot be represented as no work.
