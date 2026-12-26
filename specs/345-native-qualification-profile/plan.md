# Plan

Reuse the existing Expo applications and EAS project settings. Add the
`qualification` profile to the three `eas.json` files with the development
environment and internal distribution. Existing development bundle IDs remain
unchanged. A qualification installation may replace an installed development
client with the same ID. Production identities, signing and distribution
require a separate owner decision.

Extend the local archive and Expo configuration checks. Adapt the Android
journey foreground guard to the Android 16 `ResumedActivity:` output observed
on the connected device. Prefer the top-resumed record if present. Keep
the guard before any accessibility navigation or input.

An iOS device build requires authorized Apple signing credentials and device
provisioning. Expo Build can run iOS builds on its remote macOS workers.
The owner must authorize any cloud upload, spend and signing changes. Configure
approved development API and identity endpoints in the EAS development
environment before building. No iOS device or production release is qualified
by local source generation.

References
- [Expo Build](https://docs.expo.dev/build/)
- [Apple signing permissions](https://docs.expo.dev/app-signing/apple-developer-program-roles-and-permissions/)
- [#2](https://github.com/riqobth/bthwani/issues/2) and
  [#61](https://github.com/riqobth/bthwani/issues/61)
