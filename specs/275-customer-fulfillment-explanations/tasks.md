# Tasks

- [x] Share fulfillment choices across Store and checkout.
- [x] Explain configured methods and missing coverage in the Store page.
- [x] Verify Customer behavior and affected journeys.

The full runtime and checkout browser qualification passed 520 checks.
Focused Chrome and HTTP qualification passed 34 checks, including delivery
source and coverage readback. Customer web build, live and fast checks passed.
The sampled fulfillment invariant caught 4/4 planted defects. Native rendering
remains unverified.

- [x] Add a validated published Store read and revalidate availability on
  foreground and periodically while preserving the catalog and cart.
- [x] Verify pause, schedule changes, stale responses, failure, suspension and
  restoration through the Customer browser and owning APIs. The focused
  journey passed 25 checks in 44.43 seconds and verified retained carts.
