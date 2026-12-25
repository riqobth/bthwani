# Reference and consistency analysis

Owner: [#91](https://github.com/riqobth/bthwani/issues/91).

## Boundaries

Per [#91](https://github.com/riqobth/bthwani/issues/91), assisted global shopping
is kept independently governed from parcel transport (`logistics/parcels`) and
normal Store checkout (`commerce`). Existing Finance custody/settlement and
Fulfillment local assignment owners are reused at their proper lifecycle
boundaries rather than duplicated.

## Current status

Specification, plan and task decomposition created. Implementation tasks T002–T007
remain pending. No real external purchases, FX providers or commercial terms are
authorized in this scope.

## Current verification

Migration 294 serializes quote issue and acceptance on the request and accepts
only the latest unexpired quote. Runtime-role tests cover foreign access,
replaced quotes and stale cancellation. Customer response contract tests cover
the list projection. Purchase intent reconciliation, idempotent creation,
fulfillment-owned grouped custody, financial settlement and integrated role
journeys remain open. No external purchases are activated.

### Request creation recovery

Migration 296 requires a nonzero customer-scoped creation key. Repeating the
same command returns the current durable request state, including after a
state transition. Reusing the key with changed input conflicts. The unkeyed
runtime write is revoked and historical requests remain unchanged.

The isolated PostgreSQL runtime-role fixture and concurrent-session checks
passed for identical and conflicting retries. Go handler tests cover missing
keys and conflicts. The Customer checkpoint and the complete quote,
purchasing, distribution and settlement journeys remain pending.
