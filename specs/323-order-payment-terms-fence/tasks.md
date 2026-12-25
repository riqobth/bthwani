# Tasks

- [x] T1 Confirm current order, payment and identity owners and the reference
  decision. Record the compatibility impact at #52 and #23.
- [x] T2 Implement the Finance attempt record, guarded write, legacy
  active-hold behavior and authorized attempt read.
- [x] T3 Verify malformed terms, changed terms, cross-order request reuse,
  concurrent duplicates, cancellation/settlement races, revoked ownership,
  insufficient funds and historical receipts in isolated PostgreSQL.
- [x] T4 Extend OpenAPI, generated bindings and the Customer client with strict
  request and response validation. Verify direct HTTP behavior.
- [x] T5 Update Customer recovery and verify dropped responses before and after
  commit, read failures, reload, account switching and changed terms in the
  real Web journey. Verify durable ledger and attempt records.
- [x] T6 Record measured evidence and remaining native acceptance at the
  owning issues. Native device acceptance remains open in the owning scope.

Focused PostgreSQL tests cover the 284-to-285 upgrade, immutable evidence,
authorization, duplicate and cross-order requests, cancellation, settlement,
and identity revocation. Customer Web qualification covers HTTP validation,
lost responses, failed reads, reload, account switching, unbound legacy holds,
and changed terms. Native device acceptance remains unverified.
