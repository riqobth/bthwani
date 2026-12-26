# Native development qualification

## Outcome

Customer, Merchant and Captain have an EAS internal qualification profile
using the development environment. It produces release-mode device artifacts
for Android and iOS when authorized credentials and endpoints are available.
The profile is a preparation for device qualification and does not publish
or start a cloud build.

## Acceptance

- Preserve the existing development-client profile.
- Use the development environment, an internal Android APK and a physical
  iOS target without automatic submission.
- Inspect each application archive locally for Android and iOS and exclude
  local credentials.
- Recognize the Android 16 resumed-activity label while rejecting a different
  top-resumed application before sending input.
- Record native source generation, actual device evidence, signing and release
  readiness separately.
