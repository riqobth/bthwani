# Reference and consistency analysis

Owner: [#91](https://github.com/riqobth/bthwani/issues/91).

## Boundaries

Per [#91](https://github.com/riqobth/bthwani/issues/91), assisted global shopping
is kept independently governed from parcel transport (`logistics/parcels`) and
normal Store checkout (`commerce`). Existing Finance custody/settlement and
Fulfillment local assignment owners are reused at their proper lifecycle
boundaries rather than duplicated.

## Current status

Request creation, itemized quote review and purchase intent reconciliation are
integrated. Purchase execution, grouped delivery and financial settlement remain open. No real external purchases,
FX providers or commercial terms are authorized in this scope.

## Current verification

Migration 294 serializes quote issue and acceptance on the request and accepts
only the latest unexpired quote. Runtime-role tests cover foreign access,
replaced quotes and stale cancellation. Customer response contract tests cover
the list projection. Fulfillment-owned grouped
custody and financial settlement remain open. No external purchases are activated.

### Request creation recovery

Migration 296 requires a nonzero customer-scoped creation key. Repeating the
same command returns the current durable request state, including after a
state transition. Reusing the key with changed input conflicts. The unkeyed
runtime write is revoked and historical requests remain unchanged.

The isolated PostgreSQL runtime-role fixture and concurrent-session checks
passed for identical and conflicting retries. Go handler tests cover missing
keys and conflicts.

### Quote review and consent

Migration 297 exposes a scoped quote projection, requires a delivery estimate,
serializes quote revisions and accepts only the current unexpired quote. It
removes runtime access to the legacy purchase and assignment shortcuts. Quotes
created before this migration without an estimate require a replacement before
acceptance. Customer and Operator Web recover lost responses by reading the
durable request. The Operator must attest to reviewing availability and costs.

The isolated authenticated HTTP, Postman and Chrome qualification passed with
synthetic data. The final run took 25.52 seconds, with 23 journey checks and 10 saved
Postman cases containing 31 assertions. Chrome exercised lost responses on
creation, quote issue and acceptance. Native device acceptance and the hub,
grouped custody and settlement journeys remain pending.

### Purchase intent and reconciliation

Migration 298 binds each purchase attempt to the accepted current quote and
command, preserves immutable outcome events and blocks another attempt while
the result is unknown. A verified failure permits a new attempt or a new quote
requiring fresh consent. Historical attempts without a bound intent cannot
be resolved through the runtime API. Operator Web records reviewed evidence and
recovers lost responses. It does not execute purchases or payments.

The isolated runtime-role and concurrent-session checks passed. Authenticated
HTTP, Chrome and 17 saved Postman cases with 56 assertions passed using synthetic
data in 28.30 seconds. Chrome covered lost intent and unknown-outcome responses,
followed by reconciliation. Hub receipt, grouped custody, settlement and native
acceptance remain pending.

### Delivery destination and ownership

Migration 299 captures a saved address revision or one-time address in the
request transaction. It binds new quotes to the captured destination and
checks current service eligibility at issue, consent and purchase. Replays
retain the original snapshot after address edits or deletion. Historical
requests can attach a destination before purchase and must receive a new quote.
Customer reads the full snapshot. Sourcing reads city and area only.

Fresh design reviews identified the need for a snapshot and a separate
Fulfillment custody mapping. The existing Store delivery foreign key cannot
represent shopping groups. The unused Go lifecycle implementation was removed
because it duplicated SQL rules and allowed transitions without the durable
purchase and destination fences.

The isolated PostgreSQL fixture and concurrent sessions passed for scoped
reads, address edits and deletion, competing attachments, stale consent and
inactive areas. Authenticated HTTP, 17 Postman cases with 56 assertions, and
Chrome passed 40 journey checks in 35.20 seconds. Chrome covered a lost
creation response, saved and one-time addresses, and a lost attachment response.
Customer and Operator Web builds and `check:live` passed. The 100x verification
check detected a seeded invalid latitude in a disposable backend copy.
Native devices, hub receipt, grouped custody and financial settlement remain open.
