# Record which returned-item evidence an Operator reviewed

Owners: [Store Orders #52](https://github.com/riqobth/bthwani/issues/52) and
[Finance #23](https://github.com/riqobth/bthwani/issues/23).

An active Operator can attest that they reviewed the displayed evidence for one
inspected returned item. The attestation binds to the exact facts and journal
references presented, not to the order alone. It is not a refund decision or
authority, creates no payment obligation, and changes no Commerce, Inventory
or ledger state.

- Keep an immutable snapshot, version, timestamp and actor once per version.
- A retry of the current version returns the original receipt. A stale version
  cannot be recorded after payment evidence changes, even if totals are equal.
- Read back whether the current version was recorded, was never reviewed, or
  differs from earlier reviews. Older reviews remain historical evidence.
- Expose no private actor identity or raw journal snapshots on the Operator
  wire. Keep the existing evidence response compatible unless explicitly
  requesting attestation information. Require active scope on every read/write.
