# Expo native development build assessment

## Decision and scope

Target the three existing Expo applications on SDK 58. Select modules by
responsibility and integrate the corresponding journeys before the next native
build. Versions below are candidates from the installed Expo SDK's
`bundledNativeModules.json`. Resolve through Expo's installer and the workspace
lockfile. They are not device qualification or release approval.

| Package | SDK recommendation | Customer | Merchant | Captain |
| --- | --- | --- | --- | --- |
| expo-location | ~58.0.24 | Foreground address positioning | Foreground Store positioning | Foreground and active-mission background tracking |
| expo-image | ~58.0.19 | Product and Store images | Catalogue and Store images | Proof previews |
| expo-image-picker | ~58.0.10 | Support attachments | Product and Store photos | Proof from library when permitted |
| expo-camera | ~58.0.15 | Defer | Barcode scanning | QR and proof capture |
| expo-notifications | ~58.1.12 | Order and ride updates | Order updates | Assignment and mission updates |
| expo-task-manager | ~58.0.16 | Defer | Defer | Background location task |
| expo-maps | ~58.0.11 | Address and tracking map | Store pin where map selection is implemented | Mission map |
| expo-document-picker | ~58.0.5 | Service/support documents | Catalogue and business documents | Defer until document intake is needed |
| expo-file-system | ~58.0.18 | Add with upload/download or recovery | Add with import/export or uploads | Add with durable proof queue |

Use location, images, picking, camera, notifications and task management where
indicated in the next native build once their owning flows exist. Include maps after the provider and key configuration
is qualified. Document selection and filesystem access depend on actual
document/upload flows. A picker alone does not implement a secure upload.
Captain background tracking requires a server-authorized active mission,
bounded retry storage, freshness and stop/revocation handling. Do not collect
location outside the authorized interval.

## Other candidates

- `expo-haptics` (~58.0.8) is optional for meaningful feedback. Do not require
  it for any journey.
- `expo-network` (~58.0.6) is optional if existing connectivity signals are
  insufficient. Network connectivity does not prove API reachability.
- `expo-image-manipulator` (~58.0.16) is optional if upload resizing cannot
  meet verified limits otherwise.
- `@shopify/flash-list` (~2.3.2) is a candidate for measured long-list
  bottlenecks. Start with React Native lists and test real data.
- `@expo/ui` (~58.2.0) may supply a qualified native control where the shared
  design system needs one. Preserve the existing UI owner and verify web.
- Defer `expo-background-task` for nonurgent scheduled work. It is not a
  replacement for active location updates. Defer SQLite, audio, video and
  specialized graphics until a concrete requirement justifies them.

## Evidence and limitations

- The installed Customer, Merchant and Captain manifests already include
  Expo Router, development client, SecureStore, localization, fonts, screens,
  safe-area support, gesture handler and Reanimated. The newly proposed
  capabilities are not yet imported by the current application sources.
- The local historical Captain source includes
  `src/contexts/LocationContext.tsx`,
  `src/components/QrCodeScanner.tsx`,
  `src/components/CameraCapture.tsx`,
  `src/v3/ui/RouteMap.tsx` and `src/v3/push/remoteRegistration.ts`.
  It uses background geolocation, Vision Camera, React Native Maps and native
  notifications. These sources demonstrate requirements and lifecycle risks,
  not a qualified dependency graph for the new application.
- Local Captain revision `2d71a2136a730728e4331bedcc9ed0b1e7b09e23`,
  Customer revision `a08f30da01a8a806e47b02f97156e3e01c5e87d9`,
  platform revision `e67d253d2bb9fdf81c69d75800c54e8c1049168d`.
  The Captain location context starts and stops tracking; the scanner handles
  permission and camera startup states. The map draws markers and polylines.
- Local Delivery Plus driver revision `82d0441` has
  `src/hooks/use-location-sharing.ts` and `src/services/location.ts`.
  The hook explicitly limits sharing to foreground use. Customer revision
  `4de75ed` and restaurant revision `719c262` declare Expo image, picker
  and location packages. Foreground sharing alone does not meet Captain's
  background tracking requirement.
- The local Shopify FlashList revision `527d767` declares MIT licensing.
  Polaris revision `3f7954a` describes itself as archived. Dawn and Horizon
  are theme references, Hydrogen depends on Shopify APIs, and Skia is a
  graphics engine. None is a required app runtime dependency here.
- Fleetbase-derived platform and upstream logistics sources inform dispatch,
  tracking and custody requirements. The local platform license is AGPL v3.
  No platform code is imported by this assessment. Review exact rights and
  obligations before any proposed reuse. Enatega revision `d9eb29e`
  supplies comparison journeys. Samrim, Sambthwani and historical work
  tracking remain ideas-only under PRODUCT.
- The downloaded Fleetbase Storefront revision `1b6c0b07a850e8253ec6609632b9af8165a0c3f5`
  includes `addon/components/storefront/order/details/tracking.js` and
  `addon/components/storefront/order/panel-proof.js`. Core API revision
  `7e06d9c47c8ea7fc0a12c7858be93df46d2dcc04` includes notification
  channels and events.
- Expo Maps supports native Android and iOS, with Google Maps on Android
  and Apple Maps on iOS. Android requires an appropriately restricted Google
  Maps key and project configuration. Qualify availability in Yemen,
  attribution, map interactions and web rendering separately. Routing,
  geocoding and turn-by-turn navigation need independent service decisions.
- Expo Location background tasks require permissions, native configuration
  and TaskManager registration. OS termination and device power policies
  limit delivery. Test screen-off, permission denial, network loss and
  recovery on real devices. Never promise uninterrupted tracking.
- Push requires device registration, permission and APNs/FCM or a qualified
  push service. Implement authorized token lifecycle and notification routing.
  Keep in-app notifications available and do not expose private order details
  in lock-screen payloads. Web requires a separate qualified mechanism.
- Validate uploads on the server for authorization, type, size and retention.
  Restrict local proof access and remove temporary files after confirmed
  transfer. Never treat a local capture as a committed delivery proof.

## Verification and build

With Node 24.24.0, `expo install --check` passed in each of the three current
app directories. This checks existing dependencies only. Proposed modules
still require installation, configuration, source integration, native builds
and device verification.

After implementing the affected flows, check Expo compatibility and Web
exports, review the resolved dependency licenses and native configuration,
and reuse compatible development builds where possible. Each app already has
an EAS development profile. Cloud builds upload project sources and may incur
costs. Verify the archive, account, credentials and authorized spending before
starting a build. Verify the resulting Android clients on the physical device
and iOS on an available simulator/device as applicable.

References

- [Expo SDK 58](https://docs.expo.dev/versions/v58.0.0/)
- [Location](https://docs.expo.dev/versions/v58.0.0/sdk/location/)
- [Camera](https://docs.expo.dev/versions/v58.0.0/sdk/camera/)
- [Maps](https://docs.expo.dev/versions/v58.0.0/sdk/maps/)
- [Notifications](https://docs.expo.dev/versions/v58.0.0/sdk/notifications/)
- [Development builds](https://docs.expo.dev/develop/development-builds/introduction/)
