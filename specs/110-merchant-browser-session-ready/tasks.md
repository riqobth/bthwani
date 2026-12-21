# Tasks

- [x] Identify the hosted failure: the account menu vanished when automatic Store detail hydration replaced its enclosing layout.
- [x] Reproduce deterministically with a gated Store detail response; the old bundle failed because the menu count became zero.
- [x] Consolidate the workspace into a single persistent header, removing the alternate mount paths.
- [x] Verify the Merchant typecheck and Web export, and 59 scoped real runtime checks including draft recovery, cross-tab logout, account security, embedded previews and stock count/receiving.

Hosted Product run 50728122269 passed backend, database, scope and CodeQL but failed in the Merchant logout journey before Sonar could analyze the candidate. The local reproduction and corrected test use the same isolated identity and database, with cleanup verified. Full qualification remains pending for the next exact revision.
