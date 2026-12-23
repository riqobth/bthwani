# Qualified delivery arrival

An assigned Captain with custody can explicitly record arrival near the
snapshotted destination. A fresh, consented location and a destination pin are
required. The service checks the distance and current assignment under the
order lock. Repeated submissions recover the original arrival.

The Customer sees an in-app arrival notice and may acknowledge “أنا قادم”.
The Captain and authorized Operations see the remaining wait and response.
One reminder is available after two minutes while unacknowledged, and an
Operations escalation becomes due after five minutes. These are initial
assumptions for platform and Store Captain deliveries. Expiry never cancels,
charges, or changes custody. Operations records the outcome after contacting
the Customer through the platform.

Address preferences and Yemen quiet hours govern sound and vibration. Visual
notices remain available. External push and WhatsApp delivery are deferred.
No phone number or precise location is included in the notice. An unpinned
order continues through the existing handoff flow without a qualified bell.

Recording starts with an authorized, 30-second server challenge after the
Captain requests location permission. The subsequent position is checked
against the destination within 150 metres. Device-reported coordinates can
be spoofed and do not constitute independent proof of physical presence.
The server does not retain the submitted position in the arrival record.

Alert modes are captured for the arrival and scheduled reminder using the
address settings and local quiet hours. A deleted or changed saved address
defaults to silent. Only the Customer can read the modes. Operations opens a
real support conversation before recording the escalation outcome.

When the application leaves the foreground, discard arrival views and
recheck authorization before displaying them on return.
