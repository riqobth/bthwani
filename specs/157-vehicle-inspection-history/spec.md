# Vehicle inspection history

## Outcome
Captains and Operators can retrieve older inspection observations in their authorized workspaces.

## Requirements
- Preserve newest-first ordering with a stable report cursor and bounded pages.
- Resolve Captain cursors within the Captain's own reports. Require active Operator authority for fleet history.
- Keep existing first-page responses and immutable report data compatible.
- Retain loaded reports on a failed request and allow retry.

## Acceptance
- Verify complete, nonoverlapping pages including equal timestamps and foreign cursors.
- Verify actual HTTP access, denial and browser loading for both roles.
- Preserve existing submission and recovery behavior. Inspection observations do not certify roadworthiness.
