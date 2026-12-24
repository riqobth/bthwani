# Store commission policy authority

Owners [#23](https://github.com/riqobth/bthwani/issues/23) and
[#85](https://github.com/riqobth/bthwani/issues/85).

## Outcome

An active Operator can inspect synthetic Store commission settings. Only an
Operator with a current, separately provisioned Finance publication grant for
that Store can change its setting. The Finance owner enforces the grant at
the write. An ordinary operational role cannot publish financial policy.

## Scope

- Preserve existing synthetic settings and captured order terms. No grant,
  commercial rate, agreement approval or production activation is seeded.
- The setting is a synthetic fallback for future order captures when no
  activated agreement schedule exists for the Store and currency. Scheduled
  agreements retain precedence, and a gap in an existing schedule fails
  closed. Previously captured order terms remain unchanged.
- Publish a Store-scoped change using the current revision and a stable
  request identity. Serialize changes, reject stale revisions and conflicting
  identity reuse, and keep immutable attributable receipts.
- Recheck current role and grant before both publication and replay. A replay
  returns the original receipt. A fresh read returns the current setting and
  current permission hint.
- Keep an unconfirmed command bound to its account and Store. Retry the same
  request after a lost response. A revoked Store grant must not block other
  authorized Stores. Explicit archival retains the original intent and its
  unknown outcome for later recovery without asserting that it failed.
- Existing unversioned writes are retired. The existing commission read remains
  available. The policy workspace uses the versioned contract for edits.
- Revisions are integers from zero through 9,007,199,254,740,991. Zero means
  no explicit setting. A request identity is a nonzero UUID bound to the
  actor, Store, expected revision and requested rate. Replays return the
  original receipt, including its historical Store name and result revision.
- Preserve the distinction between an explicit setting and the synthetic
  fallback. A first explicit setting advances revision zero even if its rate
  equals the fallback. Repeating an existing rate at the current revision
  records a no-op receipt without advancing the revision.

## Acceptance

- Verify ordinary Operator, non-Operator, other-Store grant and revoked grant
  denial at the Finance operation, including replay after revocation.
- Verify immutable attributable receipts, exact replay, conflicting reuse,
  stale writes, concurrent publishers, rollback and durable readback.
- Verify migration preserves existing settings and order snapshots without
  inventing historical publication evidence.
- Verify authenticated HTTP, typed contracts and the affected Operator journey,
  including a lost response, current policy readback, revoked Store isolation
  and archival followed by replay of the original request.
