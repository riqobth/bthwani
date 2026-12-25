# Tasks

- [x] Implement bounded native navigation, search and restoration with foreground checks.
- [x] Run the three read-only journeys on the connected physical Android device.
- [x] Verify Android Hermes exports and native configuration for all three applications.
- [ ] Verify Customer cart navigation on the connected Android client without changing cart contents; record the current permission state and leave it unchanged.

The added route is covered by the Android journey unit test (20/20; 0.007s). `pnpm run check:live` passed (3.4s), and `specify check` reports the CLI ready. The device attempt took 25.10s and stopped before navigation when `adb dumpsys activity activities` timed out. The Customer package reported `ACCESS_FINE_LOCATION` denied; no permission was changed. Physical cart navigation remains unverified and this task stays open.

The device ran Android API 36 with the installed development clients connected to the local synthetic preview. Customer opened a Store, displayed the YER price, searched for an absent item and restored the results. Merchant opened the catalogue, checked price display and restored search results. Captain opened mission history and returned to the current mission. The diagnostic found no recent missing native module errors.

The Android-only Hermes exports and configuration checks passed from the source based on `982f0ff`. The installed development binaries were not rebuilt for this candidate. Physical camera scanning, push delivery, background location and screen-reader interaction remain unverified. Native binary builds require the qualified EAS route and applicable owner authorization.

Run `./dev live up ROLE` and then `pnpm run check:android-journey --serial DEVICE_SERIAL --role ROLE` with the synthetic preview session signed in. The Customer and Merchant journeys require a synthetic Store with a YER offer. The command never grants permissions or writes product data.

The latest available EAS Android development build metadata references `d280f002a19c`. The current native configuration adds Expo localization RTL settings after that revision. Installed application versions do not establish the exact artifact provenance. A new authorized Android development build and physical verification are needed for native configuration acceptance. No build was requested and no signing or device permissions were changed.

Existing native acceptance gaps also include physical QR scanning, push delivery, background location and screen-reader interaction. Test these on authorized synthetic journeys and the matching binary before claiming Android acceptance.
