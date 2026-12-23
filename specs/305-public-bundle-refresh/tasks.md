# Tasks

- [x] Reproduce stale bundle visibility in the integrated browser.
- [x] Refresh the scoped bundle pages and recover failed reads.
- [x] Verify Customer Web and the integrated Merchant/Customer journey.

The initial browser regression failed after 40 seconds of stale visibility.
The final focused Chrome qualification passed 11 checks in 59.9 seconds,
including timed withdrawal, foreground failure and retry. The Customer Web
export passed in 3.4 seconds. Native lifecycle acceptance remains unverified.

The final browser run also held an older published response until after
withdrawal and verified it could not restore the bundle. A preceding run
timed out in the unrelated Operator category editor. The full focused journey
passed on retry in 59.5 seconds. Live and fast checks passed.
