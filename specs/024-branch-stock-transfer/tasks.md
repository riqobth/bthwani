# Verification

- Qualify upgrade from retained v70 without rewriting old balances or orders.
- Exercise transfer, replay, changed intent, concurrency, revoked scope,
  insufficient free stock and return from a disabled branch on PostgreSQL.
- Verify the Merchant reads both locations and can recover a lost response
  without duplicating a transfer. Ensure checkout still uses unlocated stock.

- Lose the committed transfer response, close and re-open the panel, then
  remount on focus. Verify no automatic POST, exact manually reconciled
  receipt, and one pair of inventory ledger movements.

- In Chrome, deny the tab-local write before the first POST and prove no
  mutation is attempted. After a committed response is lost, reload the
  browser tab; manually retry the same command and verify cleanup.

- Verify a fresh native slot reads the same saved intent, another identity or
  environment cannot recover it, and denied storage cannot send it. Exercise
  restart on a native development device for end-to-end device acceptance.
