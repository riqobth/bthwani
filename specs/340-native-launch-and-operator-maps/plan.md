# Plan

Reuse the BTHWANI brand geometry and colors for deterministic launch images. Configure the existing Expo apps and verify their local EAS archives and generated native sources. Reuse existing restricted development Maps credentials without changing cloud restrictions.

Add a shared Operator map preview to existing ride, parcel and service details. Validate coordinates before producing links, and ask for consent before loading the Google embed. Keep the development gateway's additional loopback listener opt-in. Production origin and provider configuration remain owner-controlled.

Use Expo's secure UUID APIs for Captain request IDs. Customer already uses `expo-crypto` for request fingerprints. Verify native configuration, archive contents, prebuild outputs, map validation, gateway routing and affected TypeScript.
