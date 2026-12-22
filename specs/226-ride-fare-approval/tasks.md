# Tasks

- [x] Add SQL quote and approval ownership and enforce offer eligibility.
- [x] Expose and validate HTTP contracts and client operations.
- [x] Connect Operator pricing and Customer approval.
- [x] Verify permissions, revision conflicts, recovery and integrated Web journeys.

## Evidence

`pnpm run check:live` passed. The disposable `mobility-logistics` browser
qualification passed 78 checks in 154.97 seconds, including Operator fare
entry, Customer approval and Captain completion. The migration qualification
also exercises SQL ownership, stale revision and assignment denial. Native
interaction and final fare settlement remain outside this increment.

The Customer now retains the reviewed amount and currency, withdraws stale
confirmation and displays changed terms. The Web journey checks a rejected
stale approval and recovery from a lost successful response without replay.
The latest disposable mobility qualification passed 78 checks in 165.27 seconds.
