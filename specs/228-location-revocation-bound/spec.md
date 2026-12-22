# Location revocation storage bound

Issue #55. Bound revocation records per Captain and delivery. After 128
revocations, deny new starts for that Captain on the delivery. Existing
sessions remain writable until stopped, and a scoped stop cannot clear a
successor. Preserve the fail-closed marker for the delivery lifetime.
