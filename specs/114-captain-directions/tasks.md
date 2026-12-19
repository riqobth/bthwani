# Tasks

- [x] Add and test destination URL construction and eligibility.
- [x] Add explicit confirmation and failure feedback to the mission.
- [x] Verify affected types and interact with the local Web preview using synthetic addresses.
- [x] Verify the integrated Web fixture journey.
- [x] Verify the Android component with synthetic pickup and delivery destinations.
- [ ] Verify iOS handoff and the complete native journey on matching development builds.

The local Chrome preview verified cancellation and the intercepted map URL. The focused mission-history qualification passed 31 checks, including pickup and delivery directions, stale confirmation removal and recipient-name exclusion. The Captain Web export passed. Chromium could not start with sandboxing on this host, so the preview used the supported Chrome channel. No real address was sent to Google Maps.


On a connected Android API 36 development client, a temporary local fixture rendered the actual Mission component with synthetic addresses. Pickup confirmation and cancellation passed through the Android accessibility check. Both destination actions handed off to the Android system, which displayed a permission controller. No permissions were granted. Returning to BTHWANI preserved the fixture state. The external map route itself was not verified. The temporary route was removed after testing.

For a synthetic mission already available in the Captain preview, run `pnpm run check:android-journey --serial DEVICE_SERIAL --role captain --directions pickup` or use `delivery`. This check cancels the confirmation without sharing the address. iOS requires a matching available device or simulator. The Linux host has no Xcode.
