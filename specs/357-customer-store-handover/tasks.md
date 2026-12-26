# Tasks

- [x] T001 Connect the Store selector to the existing invoice handover state.
- [x] T002 Verify selection, availability and checkout through the Customer and Merchant Web journey.
- [x] T003 Record results in issue #29.

## Verification

Customer and Merchant Web exports passed. The focused delivery-sources
journey passed 16 checks, including bidirectional Store and invoice selection,
availability changes and explicit recovery when a selected delivery source
becomes unavailable. `check:live` and `check:fast` passed.

Delivery is the initial choice when a delivery source is available. Pickup
remains the default when delivery is unavailable. Native targets and visual
parity on physical devices remain unverified.
