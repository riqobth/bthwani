# Analysis

A lost ride response leaves the Customer with history alone and a second submission can create another ride. Use the existing parcel request identity pattern and retain the legacy six-argument database function for older consumers. Replays must survive later geography retirement.

## Verification

- PostgreSQL locked migration verification passed 280 checks, including legacy calls, exact replay after cancellation and area retirement, changed intent and owner isolation.
- Focused HTTP and Chrome qualification passed 54 checks. Concurrent submissions return one ride. The browser recovers a lost response after reload, including a failed readback and retry without a second POST.
- Canonical contract validation, `check:live` and `check:fast` passed.
- Synthetic accounts and Chrome were used. Native device qualification remains open. Only opaque request identifiers are stored locally.
