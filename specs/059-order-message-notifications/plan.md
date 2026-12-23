# Plan

Extend the existing Commerce message journal with per-actor, per-role read
positions. Reuse current identity and Store grants. Use the existing receipt
and Merchant order lookup to open an affected order. Keep notifications
derived from messages and read positions.

Spec Kit's local templates informed this plan and its acceptance tasks.
The Commerce Graphify extraction and existing conversation controls identify
the affected owners. Reuse shared Expo controls and semantic theme.
# Foreground recovery

Fence pending conversation reads on visibility changes. Recheck access
before restoring the message view and retain the session-scoped draft until
the owner denies access.

Restart the board read on resume even when background and foreground events
are batched into one render.
