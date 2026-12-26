# Order support
Owner: Customer support and Operator support responsibilities (PRODUCT § Identity, finance and transactional integrity).

A Customer can open an order support case, read its history and reply. An active Operator can read cases, reply and resolve them. Cases never change orders, money or custody. Only the order's Customer and active Operators may access the case. Retry an uncertain creation or reply with the same request identity and content. Resolved cases are read-only. Lists are bounded and cursor based.

Case lists are ordered by the latest message ID, so a reply brings an older case back to the top. The exclusive list cursor is the latest message ID.

The creation form shows the freshly authorized order number, Store number,
status and up to three item snapshots. The Customer can reopen the receipt to
check the order and return to the retained draft. Clear the projection on a
failed authorization read or when the app backgrounds.

When the application leaves the foreground, the support projection is hidden.
On return, the current account and selected case or order are read again before
showing a retained in-memory draft. A denied or missing resource clears its
draft and uncertain command. A write interrupted by backgrounding retains the
same request identity for an explicit retry. Drafts are scoped to the current
session and person and are never stored on the device.

Support responses expose only the validated public or authorized Operator
contract. Write receipts must match the requested order, subject, reply role
and body, resolution, or note. Invalid receipts return an unavailable response
without exposing database fields.
