# Tasks: End other sessions

- [x] T001 Add the provider operation and origin-protected proxy route.
- [x] T002 Add confirmation and feedback to account security panels.
- [x] T003 Verify native and browser session revocation against isolated Kratos.

## Evidence

Isolated Kratos qualification passed 26 checks. Native and authenticated Chrome journeys across four roles confirmed revocation, cancellation and current-session preservation. Missing and foreign origins and browser token headers were rejected. Live checks, Expo exports and Operator build passed. Graphify extracted 52 nodes and 53 edges.
# Current account-bound verification

Checkpoint `2abc8b2e` binds session listing, individual revocation and browser
logout to the verified account. The Operator shares its bound session across
admission and panels. Isolated Kratos/PostgreSQL qualification passed 21
checks in 41.66s, including browser password change, session revocation and
logout across all four applications. Native client revocation also passed.
Physical device acceptance remains open.
