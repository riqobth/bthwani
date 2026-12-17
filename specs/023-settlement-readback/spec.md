# Verify a settlement without resending it

Owner: [Finance and order terms #23](https://github.com/riqobth/bthwani/issues/23). The Operator confirms the exact order and amount using the already captured terms. If the command reply is lost, read the original committed journal entry by order, not the latest activity list, and do not send a second write to get evidence.

- A recorded receipt means the internal synthetic ledger settled the order, not that any payment provider moved money.
- If no receipt is visible, never report success. If both receipt is absent and the latest queue still shows the order, an explicit user-directed retry is available; otherwise keep a read-only verification control. A failed ledger refresh is not an empty queue.
- A linked active Operator can read the exact receipt. A missing or unrelated posting returns no receipt. The read never writes balances and the policy continues to use the original captured terms.

For a Wallet Credit with no confirmed response, retain the same idempotency key within the current browser session across reload; reject an attempt with changed recipient, currency or amount until the original intent is resolved. Store only the random key and a digest, never credentials or the raw form data. Use the server-revalidated account scope and refuse automatically replaying any credit on reopen.
