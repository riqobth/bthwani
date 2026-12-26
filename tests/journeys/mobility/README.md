# Passenger ride browser journey

Run `ride-browser.cjs` with the isolated synthetic preview running. Supply a
JSON object on stdin with `customerOrigin`, `captainOrigin`, and `customer`
and `captain` arrays containing the corresponding synthetic email and password.
Use the role-specific localhost origins printed by `./dev live status`.
The journey requires installed Google Chrome with its sandbox enabled.

The journey creates and completes a synthetic ride. It injects one failed
history read and drops the response to a committed request to verify recovery
without replay. It also interrupts a tracking read and verifies automatic
recovery and completion without manual refresh. Keep credentials out of files
tracked by Git and shell history.

The Product workflow also runs the ride and parcel journeys in the existing
disposable PostgreSQL/Kratos fixture (`--journeys mobility-logistics`). It
uses named synthetic roles, public HTTP contracts and the real Web bundles.
It verifies owner isolation, stale revisions, ride response-loss recovery,
and Customer/Operator parcel quote and cancellation readback. No provider
payment, dispatch operation or production data is used.
