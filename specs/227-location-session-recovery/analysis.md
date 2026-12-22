# Consistency analysis

The existing session-scoped stop protects a newer session from an older
delete, but a delayed start can recreate or replace a session after stop.
The native client also loses the session key on an uncertain start or stop.
Fulfillment owns the order lock and session authority. Reuse the existing
scoped API, rather than introducing an unscoped cleanup path. Existing
FleetOps comparison in #55 (a672cd1, server/src/Orchestration) covers dispatch
ownership. The session protocol is BTHWANI-specific and remains local.
