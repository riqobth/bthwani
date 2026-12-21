# Analysis

The current availability read treats a scheduled gap like an unscheduled Store. Order creation rejects that gap when capturing terms. Aligning the advisory read prevents a misleading wallet offer. The order command remains authoritative.

Reuse the existing Customer selection, retry control and Finance agreement owner. No new commercial terms are introduced.

## Verification

- PostgreSQL locked migration verification passed 272 checks, including v133, scheduled gaps, unchanged financial and stock state, upgrade and recovery.
- Focused Customer cash and gap browser/HTTP qualification passed 29 checks. The browser covers free checkout blocking and retry as well as cash selection and receipt.
- `check:live` and `check:fast` passed.
- An isolated runtime qualification with the opt-in checkout browser passed 517 checks, including independent Store baskets, lost replies, account switching and exact fixed packs.
- Browser evidence uses synthetic terms and Chrome. Native devices and full accessibility/performance qualification remain open. No provider was activated.
