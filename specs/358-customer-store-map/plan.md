# Plan

Adapt the map action observed in the Tawseel Store screen using the existing
public Store location and the explicit external handoff used by Captain
directions. Merchant publication and Operator readback remain with their
existing owners. Use the documented Google Maps URL format without a Maps
API key or a new SDK.

References include [Maps URLs](https://developers.google.com/maps/documentation/urls/get-started)
and the existing `apps/captain/src/features/delivery/DirectionsButton.tsx`.
No competitor code or map artwork is reused. The existing publication lifecycle
already controls the public point. Verify the customer handoff with an
intercepted browser request and test point withdrawal.
