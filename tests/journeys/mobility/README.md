# Passenger ride browser journey

Run `ride-browser.cjs` with the isolated synthetic preview running. Supply a
JSON object on stdin with `customerOrigin`, `captainOrigin`, and `customer`
and `captain` arrays containing the corresponding synthetic email and password.
Use the role-specific localhost origins printed by `./dev live status`.
Set `BTHWANI_BROWSER_CHANNEL=chrome` to use installed Chrome.

The journey creates and completes a synthetic ride. It injects one failed
history read and drops the response to a committed request to verify recovery
without replay. It also interrupts a tracking read and verifies automatic
recovery and completion without manual refresh. Keep credentials out of files
tracked by Git and shell history.
