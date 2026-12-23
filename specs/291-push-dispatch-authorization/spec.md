# Push dispatch authorization

Operational Android push jobs must still belong to the current device and
authorized recipient immediately before dispatch. A revoked grant, expired
offer, removed device or rotated token must prevent dispatch using the old
claim. A worker interrupted after claiming may recover through the lease,
with at most five attempts. In-app history remains authoritative. Provider
acceptance does not prove device delivery, and an unknown outcome may be
retried without guaranteeing exactly-once display.
