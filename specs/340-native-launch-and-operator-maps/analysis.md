# Consistency and verification

The preview uses only coordinates already supplied to the Operator. No location permission or new backend write is introduced. The Google embed receives coordinates only after confirmation. The external link likewise requires an explicit action. Browser keys must be restricted to the intended origins and APIs.

Local EAS archive inspection and Android/iOS source generation cover all three apps. These checks do not establish signing, device behavior or push delivery. The existing shared live profile had a migration history mismatch during inspection, so a full authenticated preview was not verified there. An isolated browser preview and gateway routing checks cover the map rendering and loopback configuration separately.

The development EAS environment listed Firebase and Android Maps variables. API, identity and account recovery URL variables were absent. No unapproved endpoint or production key was invented. Remote secret contents and device signing were not verified.

## Verification evidence

- Expo configuration, EAS archive inspection and Android/iOS source generation passed for all three apps. Online and offline Expo dependency checks passed. TypeScript passed for all four applications.
- Focused map tests, gateway Go tests, affected TypeScript and documentation checks passed. A disposable 100x sample caught 8 of 8 planted map validation defects. This sample does not establish exhaustive coverage.
- The restricted Google map rendered in an isolated browser preview. The full shared live check stopped on an unrelated, unlisted migration in the active workspace.
- The review was local. No private source was sent to a hosted review service. Native compilation, signing and device behavior remain unverified.
