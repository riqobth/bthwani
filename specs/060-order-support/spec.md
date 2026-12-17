# Order support
Owner: Customer support and Operator support responsibilities (PRODUCT § Identity, finance and transactional integrity).

A Customer can open an order support case, read its history and reply. An active Operator can read cases, reply and resolve them. Cases never change orders, money or custody. Only the order's Customer and active Operators may access the case. Retry an uncertain creation or reply with the same request identity and content. Resolved cases are read-only. Lists are bounded and cursor based.

Case lists are ordered by the latest message ID, so a reply brings an older case back to the top. The exclusive list cursor is the latest message ID.
