# Tasks

- [x] Extend the scoped order page and HTTP contract.
- [x] Connect the Merchant overview and order board.
- [x] Recover the original order after an unconfirmed transition leaves the filter.
- [x] Verify authorization, pagination, client validation and browser navigation.

## Evidence

Live and fast checks passed before the final recovery adjustment. Merchant
Web export passed after it. Focused Chrome and API qualification passed
41 checks in approximately 47 seconds, including pending navigation, denied
access, exclusive cursors and lost acceptance and rejection responses.
The full migration qualification passed 571 checks in approximately 376
seconds. The matching historical SQL fixture verifies the candidate filter
and Store isolation. Generated Go output matches the qualified generator.

The first browser run lacked a usable Chromium sandbox. The qualified Chrome
channel ran successfully. A subsequent run exposed an obsolete expectation
for a rejected order in the active filter. Exact order readback now handles
that case, and the corrected journey passed. Native interaction remains
unverified. Existing BTHWANI components and Arabic labels were retained.
The design context launcher requested target selection, so the existing
Merchant context and design tokens were inspected directly.
