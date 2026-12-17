# Review original payment evidence for inspected returns

Owners: [Store Orders #52](https://github.com/riqobth/bthwani/issues/52) and
[Finance #23](https://github.com/riqobth/bthwani/issues/23).

An active Operator can read inspected returns alongside original line and order
amounts and exact internal ledger references. This is an evidence queue, not a
refund quote, authorization, settlement, or external payment proof. Merely
opening the queue writes nothing. No names, addresses, account identifiers,
commercial terms, or provider credentials are disclosed by this surface.

- Include inspected items only, newest inspection first with stable keyset
  pagination. Do not conflate a failed read with an empty queue.
- Show no payment required, no observed ledger evidence, held, released,
  settled, or conflicting evidence as distinct states. The expected hold
  principal and currency are checked against the original order.
- The request is read-only and current Operator access is verified in the
  gateway and at the database owner. Exact immutable journal records are not
  computed from a balance or inferred from a completed order.
