# Verification

- Qualify an empty additive audit table on retained data and confirm no raw
  snapshot access from the runtime role.
- Test the original held and later settled version, stale denial, exact
  immutable replay, revocation, and unchanged journal and inventory.
- Verify concurrent identical attestations return the same receipt and persist
  one snapshot in PostgreSQL.
- Race an attestation replay with settlement and verify no stale version is
  newly recorded.
- Confirm and recover the write in the actual Operator UI. Dismissing the
  confirmation must not send a write.
