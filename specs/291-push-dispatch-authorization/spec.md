# Push dispatch authorization

Operational Android push jobs must still belong to the current device and
authorized recipient immediately before dispatch. A revoked grant, expired
offer, removed device or rotated token must prevent dispatch using the old
claim. A worker interrupted after claiming may recover through the lease,
with at most five attempts. In-app history remains authoritative. Provider
acceptance does not prove device delivery, and an unknown outcome may be
retried without guaranteeing exactly-once display.

An Android retry uses the same notification tag for the same durable job.
Distinct jobs use distinct tags. A notification already present in the Android
drawer is replaced on retry. Dismissed notifications can reappear after an
unknown outcome, and provider acceptance does not establish device delivery.
The worker accepts a provider response only when it contains a valid FCM
message resource name. An empty, malformed, oversized or interrupted response
remains eligible for bounded retry.
