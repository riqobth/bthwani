# Native launch configuration and Operator map previews

## Scope

Development environment work is tracked in [#2](https://github.com/riqobth/bthwani/issues/2). The map previews support the existing [ride](../225-ride-access-and-pins/spec.md) and [parcel](../224-parcel-access-and-pins/spec.md) journeys and service requests. This work does not change their data contracts or grant access to locations.

## Acceptance

1. Customer, Merchant and Captain have branded native icons, Android adaptive icons and splash screens included in the EAS archive and generated native sources.
2. Android development builds require matching Firebase configuration and a restricted Maps key. Keep credentials out of Git and logs.
3. Operator can open a preview for each available, valid pickup or drop-off coordinate. Sharing the point with Google requires explicit confirmation. Provide an external map link and a clear fallback when the embedded map is unavailable.
4. The existing restricted local browser key works on its allowed origin. Other origins require separately configured restrictions.
5. Document API and identity endpoint configuration and distinguish source generation from device or release acceptance.
6. Use the existing Expo UUID generator for Captain request IDs. Add `expo-crypto` only to apps using its APIs.
