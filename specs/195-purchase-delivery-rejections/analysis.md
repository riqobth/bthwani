# Analysis

The existing receipt command increases stock and cancellation closes the outstanding quantity. Neither records a rejected delivery awaiting replacement. Rejection evidence has no stock or financial effect. Validate the quantity against the outstanding amount under the order lock. A later replacement may be accepted through the existing receipt command. Preserve the original evidence on retries and prevent cross-store access.

Verification covers scoped reads and writes, concurrent identical requests, changed intent, unchanged stock, replacement receipt and browser recovery after a lost response. Rejected quantities describe a delivery attempt and do not reduce the outstanding order. No refund or financial adjustment is generated.
