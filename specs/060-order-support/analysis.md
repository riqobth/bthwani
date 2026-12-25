# Support case page consistency

The Go response boundary now checks that a page includes the case's latest
message when the cursor permits it, and rejects messages newer than the
case's reported latest message. Older pages remain valid with an exclusive
cursor. This prevents a stale or contradictory readback from being displayed
as a current case.

Focused tests cover both Customer and Operator, missing or stale latest
messages, future messages, and older pages. The isolated support journey passed
47 HTTP checks and authenticated Customer and Operator Chrome checks in
44.14 seconds. The harness removed its containers and anonymous volumes.
Native background and foreground behavior remains unverified on devices.
