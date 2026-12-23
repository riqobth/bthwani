# Plan

Fulfillment owns arrival qualification and the immutable arrival time.
Serialize commands with delivery transitions using the order lock. Resolve
address preferences through the saved address and order customer, defaulting
safely when it has been deleted. Communications owns in-app notice policy.
Use durable scheduled times and scoped read projections for the single
reminder and overdue queue. Acknowledgement suppresses pending reminders and
escalation. Record Operations resolution explicitly, preserving custody.

Expose scoped Customer, Captain and Operations actions and projections.
Verify proximity boundaries, stale location, permission revocation,
concurrent acknowledgement, replay, quiet hours, role isolation, recovery
and affected Web/native consumers. Compare existing Fleetbase dispatch
behavior without importing unqualified code.

Fleetbase reference snapshot c957738fcb1729f00123cfd66dd75fd0f5a183d2,
console/app/controllers/console/settings/notifications.js and
console/app/models/notification.js, separates recipient/channel configuration
and read timestamps. Its company-wide channel settings do not qualify arrival
or address quiet hours. Retain BTHWANI's scoped ownership and use its existing
delivery and notification boundaries. No upstream code is imported.

The one-time challenge binds the submission to the current authorized
assignment and bounds its server receipt time. It does not attest GPS
hardware. The support domain creates the operator-authored case and message
with a replay key. The Operations queue exposes due arrivals and links to
that case. The customer receives the message through the existing support
inbox. In-app polling provides notices while the application is open.
