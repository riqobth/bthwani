# Tasks

- [x] Integrate both service workspaces with the Customer session.
- [x] Remove redundant service login boards while retaining service content.
- [x] Verify navigation, session restoration and service journeys on Web.
- [x] Record checks and remaining acceptance gaps.

## Evidence

`pnpm run check:live` and `pnpm run check:fast` passed. The focused
mobility-logistics qualification passed 65 HTTP checks and the Chrome
parcel and ride journeys. The ride browser test checks shared sign-in,
reload and logout protection for both service routes. A separate live
preview Chrome smoke verified those transitions after limiting service
workspace reads to account admission and the service panels' own reads.

Android interactive verification remains incomplete. The device entered
Android settings during the attempted smoke, so foreground checks stopped
the test. Native acceptance and independent review remain open.
