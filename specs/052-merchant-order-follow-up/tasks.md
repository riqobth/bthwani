# Verify

- Apply migration without changing persisted orders, stock or money.
- Confirm live queue inclusion and removal after acknowledgement, receipt and
  inspection. Lose both replies that remove work, and verify exact readback
  without retrying writes.
- Reject cross-account and revoked Store reads; preserve Customer filters
  and legacy list shape. Verify the actual rendered Merchant view.
