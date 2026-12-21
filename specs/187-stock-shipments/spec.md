# Stock shipments to branches

## User scenario

A Merchant dispatches available central stock to a branch. The destination receives it in parts and the Merchant records returned or lost quantities.

## Requirements

- Remove stock from the central balance at dispatch and add it to the branch only on receipt.
- Track received, returned, lost and outstanding quantities without exceeding the dispatch.
- Restore returned stock to the central balance. Record loss with an explicit reason.
- Preserve the stock unit while shipments remain outstanding.
- Restrict access to the active Store owner and grant. Replay identical commands safely.
- Provide scoped history and recover pending commands after a reload.

## Acceptance

- PostgreSQL verifies stock balances, movement links, authorization and replay.
- HTTP and browser journeys verify dispatch, partial arrival and lost-response recovery.
