# Consistency analysis

The profile keeps development identifiers and uses internal distribution.
It is not a production signing or store-submission configuration. Local EAS
archive inspection does not upload or prove a signed binary. Local native
source generation does not establish iOS runtime behavior. The Android
foreground guard recognizes the observed operating-system output and still
rejects a different top-resumed package. Device navigation requires a running
compatible synthetic API and a valid development session.

## Local verification

The working tree was based on `81ab1934`. `pnpm run check:expo-native`,
`pnpm run check:expo-prebuild` and `pnpm run check:eas-archive` passed for
Customer, Merchant and Captain. The archive check inspected development Android
and qualification Android and iOS archives. The Android journey unit tests
passed, and `pnpm run check:android-device` detected the connected device
without a missing native module in the inspected logs.

The device was on its launcher and the shared development API had pending
schema activation. The foreground guard prevented navigation. No actual
device journey, iOS runtime, signed binary, cloud build or store release was
qualified. No cloud upload or signing operation was started.
