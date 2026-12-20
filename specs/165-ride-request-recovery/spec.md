# Passenger ride request recovery

- A Customer may submit a ride with an opaque request identifier.
- Replaying the same identifier and intent returns the current original ride. Changed intent conflicts.
- Recover by owner-scoped read after a lost response or reload without automatically submitting again.
- Existing clients without an identifier remain compatible.
