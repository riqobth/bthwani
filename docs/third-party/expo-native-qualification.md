# Expo native capabilities

## Scope and decision

The three apps use Expo SDK 58. Select native modules by BTHWANI responsibility,
using the installed SDK's bundled native module versions and the workspace lock.
Keep the shared Expo runtime and TypeScript versions aligned across the three
apps and ui-expo. Native module changes require a compatible development client
to be rebuilt before device verification.
The historical Samrim archive is an ideas reference only. Its package list is
not a requirement for this product.

| Module | SDK version range | Customer | Merchant | Captain | Purpose |
| --- | --- | --- | --- | --- | --- |
| `expo-location` | `~58.0.24` | Yes | Yes | Yes | Address, Store position, active mission location |
| `expo-maps` | `~58.0.11` | Yes | Yes | Yes | Native map rendering |
| `expo-image` | `~58.0.19` | Yes | Yes | Yes | Product, Store and proof images |
| `expo-image-picker` | `~58.0.10` | Yes | Yes | Yes | User-selected attachments and photos |
| `expo-document-picker` | `~58.0.5` | Yes | Yes | Yes | Service, business and onboarding documents |
| `expo-file-system` | `~58.0.18` | Yes | Yes | Yes | Bounded local file handling and transfer recovery |
| `expo-audio` | `~58.0.12` | Yes | Yes | Yes | Explicit voice recording and playback |
| `expo-notifications` | `~58.1.12` | Yes | Yes | Yes | Device notifications |
| `expo-haptics` | `~58.0.8` | Yes | Yes | Yes | Optional tactile feedback |
| `expo-camera` | `~58.0.15` | Yes | Yes | Yes | Customer delivery QR, Merchant GTIN; Captain capture remains unimplemented |
| `expo-task-manager` | `~58.0.17` | No | No | Yes | Background location tasks |
| `expo-video` | `~58.0.14` | Yes | Yes | No | Approved short media and previews |
| `expo-sharing` | `~58.0.25` | Yes | Yes | No | User-initiated document sharing |
| `expo-image-manipulator` | `~58.0.16` | No | Yes | No | Catalogue image resizing |

These modules are installed and linked. They do not yet provide complete
product journeys. The owning features still need platform adapters, API
contracts and permission handling. Avoid requesting permissions at startup.

Current source consumers include Customer and Merchant order audio and PDF
sharing, Merchant catalogue image selection and barcode scanning, Customer
catalogue image rendering, and Customer and Captain native delivery maps.
Customer and Merchant address suggestions use foreground location.
Captain location sharing uses TaskManager. Haptic confirmation is used after
successful user actions.

Some installed capabilities still lack a product consumer. In particular,
short-form video has no implemented publication/playback journey, Merchant map
selection is not implemented, and Captain camera capture and photo proof are not
implemented. Customer and Captain image picking also lack a current feature.
Qualify their owning journeys or remove unused native modules and permission
configuration before the final build decision. Adding a native module later
requires another native build. Do not interpret successful source generation
as proof of these features.

## Native configuration

Audio recording is foreground-only. Microphone permission is requested when
the user chooses to record. Captain has background location configuration;
start and stop tracking only for an authorized active mission. Customer and
Merchant use foreground location. Camera capture and photo selection require
appropriate user action. Test denial, restricted permissions and recovery.

Expo Maps uses Google Maps on Android and Apple Maps on iOS. Android map
rendering needs a restricted Google Maps key and native configuration.
Provider availability in Yemen, credentials, pricing, routing and geocoding
remain to be qualified. Maps do not calculate
routes or provide turn-by-turn navigation on their own.

Operator shows pickup and drop-off previews for rides, parcels and service
requests when valid coordinates are available. The operator confirms before
coordinates are sent to Google. The preview also offers an external map link.
Configure `VITE_GOOGLE_MAPS_BROWSER_KEY` with a browser key restricted to the
actual web origin and Maps Embed API. For the existing local restricted key,
use `BTHWANI_OPERATOR_MAPS_PREVIEW=1 ./dev live up operator` and open
`http://localhost:13000`. Other development origins require their own key
restriction and `VITE_GOOGLE_MAPS_BROWSER_ORIGIN_CONFIGURED=true`. Production
needs a separately authorized key and origin. Never commit the key.

The three mobile apps share generated BTHWANI launch assets. Regenerate them
with `node infra/dev/generate-native-brand.cjs` and check them with the same
command plus `--check`. `check:expo-native`, `check:eas-archive` and
`check:expo-prebuild` verify their configuration, inclusion and generation.

Customer uses `expo-crypto` for SHA-256 request fingerprints. Captain uses
its secure UUID generator for vehicle assignment requests. Merchant and other
Captain flows use Expo's built-in UUID export. Prefer that export when only a
UUID is required. Add `expo-crypto` for other apps when they use its APIs.
`expo-secure-store` remains responsible for the existing protected local data.

Push requires a qualified APNs/FCM or push-service configuration, device
registration and revocation. Web notifications need separate handling.
Do not include private order details in lock-screen notifications.

Voice and document attachments require server-owned authorization, size and
format validation, retention and deletion policies, protected storage and
retry handling. Current order messages accept text. A local recording or
picked document is not a sent message. Obtain consent and preserve a visible
recording state. Test interruption, denial and upload failure.

## Deferred and existing capabilities

The existing SDK, Router, development client, SecureStore, localization, fonts,
linking, safe-area, screens, gesture handler and Reanimated remain in place.
Use React Native and qualified Expo UI controls within the existing design
system. Evaluate `@expo/ui` for specific native controls with Web parity.

Do not add `expo-calendar` or `expo-contacts` without an authorized journey
requiring access. `expo-keep-awake` is useful only for a demonstrated
screen-on need. `expo-print` can produce PDFs, but authoritative invoices
must come from the finance owner. `expo-store-review` and `expo-updates`
require their own distribution decisions. `expo-web-browser` is useful for
an approved external browser flow. `expo-network` is a candidate for
connectivity signals, which do not prove server reachability.
`expo-application`, `expo-device`, `expo-asset`, `expo-clipboard`,
`expo-linear-gradient`, `expo-blur`,
`expo-status-bar` and `expo-system-ui` should be direct dependencies only
when their APIs or configuration are used. Some are already transitive.
Avoid adding `expo-background-task` for continuous GPS. Evaluate FlashList
and Skia for measured list or graphics needs. Defer SQLite until a bounded
recoverable data requirement is established.

## Reference evidence

Local historical Captain revision
`2d71a2136a730728e4331bedcc9ed0b1e7b09e23` contains location context,
QR scanning, camera capture, native notifications and route maps.
Its background geolocation and camera libraries are not automatically
adopted. Local Customer revision `a08f30da01a8a806e47b02f97156e3e01c5e87d9`
and platform revision `e67d253d2bb9fdf81c69d75800c54e8c1049168d` remain
reference assets. The platform license is AGPL v3.

Delivery Plus driver revision `82d0441` explicitly shares location in the
foreground. Customer `4de75ed` and restaurant `719c262` declare image and
location modules. Enatega revision `d9eb29e` provides journey comparisons.
Fleetbase Storefront revision `1b6c0b07a850e8253ec6609632b9af8165a0c3f5`
includes order tracking and proof components. Core API revision
`7e06d9c47c8ea7fc0a12c7858be93df46d2dcc04` includes notification channels.
Shopify FlashList revision `527d767` declares MIT licensing; Polaris
`3f7954a` is archived. Dawn, Horizon, Hydrogen and Skia provide specialized
references. No source code is imported from these projects. Samrim,
Sambthwani and historical work tracking remain ideas-only under PRODUCT.

The Samrim archive `426d67b` declares many modules in every app. This
assessment selects by product use and does not treat a manifest declaration
as evidence of working behavior.

## Verification

With Node 24.24.0 and pnpm 12.27.0, Expo `install --check` and TypeScript
checks passed for each app. Expo config introspection produced Android and
iOS configurations. Only Captain includes background location permissions.
Autolinking resolved audio, maps and document picker for Android and Apple
in each app. Web exports passed for all three apps.

Run `pnpm run check:expo-native` for local Android/iOS configuration
introspection and address formatting checks. The check verifies application
identifiers, development APK profiles, microphone permissions and that only
Captain enables background location. The iOS development bundle identifiers
match the Android package names. Apple signing and registration still need
qualification.

Run `pnpm run check:eas-archive` with the authenticated EAS CLI to inspect
the three local archive copies. This command does not start a build or upload
an archive. It checks required workspace inputs and rejects local credentials,
repository metadata and analysis outputs. The root `.easignore` controls
the archive. EAS file variables supply Android Firebase configuration during
the eventual build. See [Expo archive inspection](https://docs.expo.dev/build-reference/easignore/).

With local Firebase and Maps configuration present, run
`pnpm run check:expo-prebuild` to generate Android and iOS native sources
in temporary archive copies. It checks the generated location permissions,
microphone explanation and Android Maps/Firebase configuration. It removes
the temporary copies afterward. It does not compile, sign or submit apps.
Native compilation and physical-device behavior remain unverified.

Native builds and physical device behavior remain unverified. After
implementing the owning journeys, qualify uploads, recording, permission
denial, screen-off tracking, battery use, reconnect, notification delivery
and map rendering. EAS development profiles exist. Verify project ownership,
archive contents, credentials and authorized costs before a remote build.
Changing native modules or their configuration requires a new build.

## Development cloud configuration

A separate Google Cloud project with Firebase enabled was created for native
development. Android Firebase apps are registered for the Customer, Merchant
and Captain development package IDs. Firebase and Google Cloud share the
same project. Each Android Maps key is restricted to its package, the
existing EAS signing certificate and the Maps SDK for Android API. Recheck
restrictions when signing credentials change.

The three EAS development environments contain `GOOGLE_SERVICES_JSON` as a
secret file and `GOOGLE_MAPS_ANDROID_API_KEY` as a sensitive variable.
Local equivalents are ignored by Git. The shared Expo configuration checks
the Firebase package ID and refuses an Android EAS build without both
inputs. Never commit service account credentials or API key material.

The development environments did not list `EXPO_PUBLIC_API_URL`,
`EXPO_PUBLIC_IDENTITY_URL` or `EXPO_PUBLIC_ACCOUNT_RECOVERY_URL` on
2026-12-26. Configure reachable, approved HTTPS endpoints before distributing
a client that uses those services. Development clients loaded through Metro
also need these variables in the Metro environment. Do not use a device's
`localhost` to address the development host. EAS variable listings establish
presence only and do not verify secret contents or signing certificates.

Google Cloud reported billing enabled for the development project on
2026-12-18. Billing can incur charges for billable usage. Google Maps
requires an appropriately billed project and the enabled SDK. FCM server
delivery credentials and iOS APNs configuration remain
unprovisioned. Android registration alone does not establish push delivery.
See [Google Maps setup](https://developers.google.com/maps/documentation/android-sdk/get-api-key).

Local checks include `node --test infra/dev/expo-native-config.test.cjs`,
application TypeScript and the client qualification tests. Merchant CSV
selection validates a bounded UTF-8 document and lets the merchant confirm
one row into the existing product form. It does not upload the document or
perform bulk creation. Device selection remains to be verified.

Customer saved addresses and checkout, and the Merchant Store draft, offer
an optional native street suggestion. The user initiates foreground location
and device reverse geocoding, then explicitly accepts the editable result.
The selected service area is unchanged. The app does not save coordinates
through this feature. Web retains manual entry. Geocoder coverage and accuracy
in Yemen require device verification.

Native haptics confirm user-initiated delivery transitions, recorded Customer
checkout and Merchant product image changes. They run after server
confirmation and cannot affect the result. Web uses visual feedback only.
Device behavior remains unverified. Android uses the system confirmation
effect. See [Expo Haptics](https://docs.expo.dev/versions/v58.0.0/sdk/haptics/).

Captain active missions offer an explicit foreground location request and
native Google Maps or Apple Maps view. Web displays the coordinates.
This is a point-in-time view. It does not publish location to the server
or implement background tracking. Permission denial and location errors
are handled. TypeScript and local Android JavaScript and web exports
passed. Native map rendering on a device remains unverified.

Customer and Merchant order conversations support explicit voice recording,
local preview, deletion before sending, and authorized playback. Recordings
are limited to 1 MiB, with a 30-second recording timer. The server checks
the container signature and stores audio under the existing order conversation
authorization. Retry uses the original request ID and exact bytes. Audio
is fetched on demand and is not included in message list responses.
The recording stops on app backgrounding. Device microphone, playback,
browser codec support and interrupted recording still require device testing.
This does not implement support-case or Captain voice messages. Audio follows
the existing order-message retention; a separate retention and deletion
policy has not been established.

Native device alerts can be enabled per app on the device. While the app
is open, Customer observes order messages and support updates, Merchant
observes messages for the selected Store, and Captain observes new offers.
The initial snapshot is silent and repeated events are deduplicated.
Notifications contain generic text only. The inbox remains the source of
truth if local delivery fails. This feature does not provide FCM/APNs
delivery when the app is backgrounded or closed. Web retains the in-app inbox.
Physical notification behavior remains unverified.

Android background push has an opt-in device registration and a durable
outbox for order messages and eligible Captain offers. The worker rechecks
recipient eligibility, leases work, retries transient or unknown outcomes,
and removes unregistered tokens. An unknown provider outcome can produce a
duplicate notification. Payloads contain generic text and the device token,
with no order or personal details. Registrations expire after 30 days
without refresh. Logout attempts to unlink the device before ending the
session, and an unavailable server can delay that unlink.

The worker is disabled unless `BTHWANI_FCM_PROJECT_ID` is explicitly set.
Its Google Application Default Credentials must have permission to send
FCM messages for that project. Prefer a dedicated keyless workload identity.
Do not create or commit private keys. An owner must authorize the service
identity and IAM permissions before enabling delivery. The device must
have a compatible native build and notification permission. iOS APNs and
background support-case notifications are not implemented. No real FCM
message has been sent in qualification. See
[FCM HTTP v1 authorization](https://firebase.google.com/docs/cloud-messaging/send/v1-api)
and [Expo native tokens](https://docs.expo.dev/versions/v58.0.0/sdk/notifications/).

The local PostgreSQL fixture checks recipient scope, lease/retry behavior,
registration removal and Captain offers. Provider outcomes are tested against
a local HTTP server. Physical delivery remains unverified.

Captain location sharing is available by explicit opt-in during authorized
or picked-up missions on native devices. The Expo task requests foreground
and background permissions and uses a visible Android foreground service.
Only the assigned active Captain can start a server session or publish to it.
The server retains one latest point per order, limits updates to one per five
seconds, and rejects writes after the 12-hour session expires. The customer
can request the latest point for their own order for up to 90 seconds after
its last update. Completion removes the point and session. Stop and logout
clear local credentials and attempt server revocation. A failed revocation
can leave the server session active until completion or expiry, with the
last point no longer visible after 90 seconds.

The native task stores the session token in device SecureStore only during
sharing, scoped to the configured API and identity origins. iOS uses
after-first-unlock device-only access for screen-off execution. The app does
not queue historical coordinates or retry old points. Browser clients cannot
share background location. Network loss, OS suspension, permissions, device
restart and battery behavior require physical-device qualification. The
customer map and native background execution have not been verified on a
device. Expo documents platform and termination limitations in
[Location](https://docs.expo.dev/versions/v58.0.0/sdk/location/) and
[TaskManager](https://docs.expo.dev/versions/v58.0.0/sdk/task-manager/).

Merchant catalogue supports explicit GTIN assignment and Store-scoped lookup.
The native camera scans EAN-8, EAN-13, UPC-A and ITF-14. Manual entry remains
available on Web and when camera permission is denied. Check digits are
validated and identifiers are normalized to 14 digits. A Store cannot assign
the same GTIN to two different SKUs. Updates compare the previous identifier
and can be safely reread after an uncertain response. Removing an identifier
preserves the SKU, stock and offers. The camera closes when the catalogue is
hidden or the app goes into the background. Native scanning requires a
physical-device test. See [Expo Camera](https://docs.expo.dev/versions/v58.0.0/sdk/camera/).

Merchant product images can be selected or captured, previewed and explicitly
saved. The app resizes images before upload. The server accepts bounded JPEG
or PNG, decodes and re-encodes to JPEG to remove metadata, and compares the
previous image digest before replacement or removal. Images belong to a
Store SKU. Public access is limited to published, available catalogue offers
and the current digest. Customer Store pages load images on demand and retain
a placeholder when unavailable. Camera, gallery and image rendering require
physical-device verification. See [Expo ImagePicker](https://docs.expo.dev/versions/v58.0.0/sdk/imagepicker/).

Customer and Merchant order conversations accept explicitly selected PDF
documents up to 1 MiB. Only participants authorized for that order can read
or send them. Exact retries reuse the original message and conflicting
requests are rejected. Documents are downloaded or shared only on request.
The server checks size and PDF markers. These checks do not establish that
a PDF is safe to open. The app does not render or execute its contents.
Native selection, sharing and platform cache behavior still need device
verification. See [Expo DocumentPicker](https://docs.expo.dev/versions/v58.0.0/sdk/document-picker/)
and [Expo Sharing](https://docs.expo.dev/versions/v58.0.0/sdk/sharing/).

No EAS remote build has been started. Before requesting one, finish the
affected product journeys and their backend authorization, data handling,
failure recovery and local verification. Device-only behavior remains
unverified until a suitable native binary is available. Remote build
authorization and costs must be reviewed separately.

## References

- [Expo SDK 58](https://docs.expo.dev/versions/v58.0.0/)
- [Audio](https://docs.expo.dev/versions/v58.0.0/sdk/audio/)
- [Document picker](https://docs.expo.dev/versions/v58.0.0/sdk/document-picker/)
- [Location](https://docs.expo.dev/versions/v58.0.0/sdk/location/)
- [Maps](https://docs.expo.dev/versions/v58.0.0/sdk/maps/)
- [Notifications](https://docs.expo.dev/versions/v58.0.0/sdk/notifications/)
- [Video](https://docs.expo.dev/versions/v58.0.0/sdk/video/)
- [Development builds](https://docs.expo.dev/develop/development-builds/introduction/)

### Android development client diagnostics

After `./dev live up all`, run `pnpm run check:android-device` to inspect
recent errors from running installed clients. Launch requests alone do not
prove that JavaScript started. The diagnostic reports missing native modules
without displaying raw device logs. A stopped process has unknown status and
a clean log does not prove full functionality.

The connected Android device exhibited missing `ExpoLocation` in Captain
and `ExpoLocalization` and `ExpoPushTokenManager` in Merchant. Customer's
process was not running at the time of inspection. The installed clients
therefore cannot qualify the current native features. A compatible new
development binary is required for affected native verification. No remote
build was started.

### Delivery code scanning

Captain can explicitly reveal the existing delivery code as a QR. Customer can
scan it for the selected order on Android or iOS, review the populated code,
and explicitly confirm receipt. Manual entry remains available. The QR contains
the order ID and proof only. The server remains responsible for verifying the
proof and current order revision.

The implementation uses [qrcode-generator 2.0.4](https://github.com/kazuhikoarase/qrcode-generator)
(MIT) for encoding and React Native views for rendering. The installed package
and its integrity are pinned in the workspace lock. A vector rendering
dependency was evaluated and omitted because its transitive CSS parser had
published advisories. The QR uses fixed light-theme design roles for contrast.
Device scanning, camera permission recovery and rendering performance remain
unverified on a compatible binary.

Local Android and Web JavaScript exports, Expo dependency checks, native
configuration introspection, archive checks and Android/iOS source generation
passed. No remote build was run.

### Cloud configuration readback

On 2026-12-18, read-only checks reported billing enabled and the Maps SDK for
Android, Firebase and FCM APIs enabled in the development project. Each local
Firebase file matched its application package. EAS reported both required
development variable names for all three projects. Values were not printed or
retrieved. API enablement does not verify delivery authorization or establish
a zero-cost limit. No messages were sent, IAM policies changed, or builds started.

### Fingerprint tooling dependency

The Expo fingerprint dependency requested minimatch 10.2.6, affected by
[globparts amplification](https://github.com/advisories/GHSA-g3hv-75wg-m249)
and [incorrect escaping](https://github.com/advisories/GHSA-c859-jr93-m5j4).
The workspace overrides only the fingerprint owner to minimatch 11.0.10.
This crosses a major version and should be removed when Expo supplies a
compatible patched dependency. On 2026-12-18, full and production pnpm audits
reported zero advisories. Android/iOS fingerprint source inventories and hashes
were unchanged for all three applications across the override. Local source
generation and configuration checks also passed. Requalify fingerprint
behavior when changing Expo or this override.

### Remaining feature and authorization decisions

| Capability | Customer | Merchant | Captain |
| --- | --- | --- | --- |
| Camera | Opt-in delivery QR scan | GTIN scan and product photo capture | No implemented capture or scan. Existing handoff uses displayed code. |
| Image picker | No implemented picker journey | Catalogue product images | No implemented picker journey |
| Maps | Delivery point display | Store address suggestion only. Map selection and persisted coordinates are unimplemented. | Current position preview |
| Video | Package installed. No approved media source or playback journey implemented. | Package installed. Publication, rights review and preview are unimplemented. | Not installed |
| Background notifications | Android registration and outbox | Android registration and outbox | Android registration and outbox |

Before building, decide the actual initial media and evidence journeys with
their owners. Remove unused native permissions and packages if those journeys
are deferred, or implement their authorized contracts and recovery first.
Video publication needs ownership, review, expiry and takedown before a
playback URL can be admitted. Camera proof must not replace the delivery
confirmation authority. iOS APNs background delivery is unimplemented.

A read-only project IAM inspection on 2026-12-18 found no explicit
FCM-specific project role bindings. This does not establish effective
permissions inherited through other roles or policies. The owner must
authorize a dedicated sender identity and its permissions before enabling
the worker. No service account keys were created. See
[FCM HTTP v1 authorization](https://firebase.google.com/docs/cloud-messaging/send/v1-api).
