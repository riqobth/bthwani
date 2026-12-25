# Plan

Extend the notification SQL owner with a lease and token fenced authorization
check using the existing recipient predicates. Recheck before calling FCM,
then finish through the existing lease fence. Retire abandoned exhausted jobs
on claim. No new provider, permissions or payload data.

Fleet-Ops at `a672cd15f38199ae8f32e392a54e08c24999613f` provides queued event
notifications in `server/src/Listeners/NotifyOrderEvent.php` and expiry-aware
offers in `server/src/Notifications/OrderPing.php`. The reference also supports
multiple delivery channels. BTHWANI already owns its recipient predicates and
private in-app history. Reuse those predicates at dispatch, with a generic
payload and bounded retries. No external code, dependencies or channel
configuration are imported. Provider acceptance and device delivery remain
separate. A revocation concurrent with an already dispatched request cannot
recall that request.

For an unknown provider response, pass the queue job ID as a stable Android
notification tag. The existing notification is replaced while it remains in
the drawer, and distinct jobs remain separate. Firebase documents this field
in its [HTTP v1 Android notification contract](https://firebase.google.com/docs/reference/fcm/rest/v1/projects.messages#androidnotification).
No order, person, address, message content, or new provider is introduced.
