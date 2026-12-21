# Tasks

- [x] Define and verify domain page reads and HTTP contracts.
- [x] Integrate Customer history, lookup and polling.
- [x] Verify ownership, paging, recovery and affected Web journeys.

## Evidence

- PostgreSQL migration verification passed 391 checks, including the
  customer history fixture for both domains and foreign access.
- `pnpm run check:live` and `pnpm run check:fast` passed.
- Customer Web export and the focused mobility/logistics Chrome journey passed.
  The browser exercises simulated long history and real service transitions.
- The focused HTTP journey passed 69 checks, including cursor validation and
  owner isolation. Native device acceptance and independent review remain open.
- Both Customer Web histories now clear private rows on a denied page or
  lookup and offer an explicit reload. Chrome verifies denied paging and
  recovery for rides and parcels without a write.
- Customer Expo Android and iOS JavaScript exports passed for this change.
  Device interaction remains unverified. The connected device was running the
  Captain client, which was left undisturbed.
- Android physical-device readback now opens both service history screens
  against the local synthetic preview. This verifies navigation and screen
  availability. Populated history, denial and delayed responses remain
  covered by the Chrome and PostgreSQL checks above.
- Android additionally verified exact-ID search and readback for one cancelled
  synthetic ride and parcel through the public API and local preview. The
  records were created and cancelled through the owning endpoints. Device
  denial and delayed responses remain unverified.
