# Captain location session recovery

Issue #55. Stopping a session prevents delayed starts and writes for that
session from restoring location sharing. The native app persists session intent
before starting and retains a scoped stop until the server confirms it.
Collection stops locally even when the server is unavailable. Recovery must
never clear a newer session or upload a point for a pending stop.
