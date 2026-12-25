# Plan — Assisted global shopping

Owners: [#91](https://github.com/riqobth/bthwani/issues/91), [#23](https://github.com/riqobth/bthwani/issues/23), [#52](https://github.com/riqobth/bthwani/issues/52), [#55](https://github.com/riqobth/bthwani/issues/55), [#57](https://github.com/riqobth/bthwani/issues/57).

## Architecture

1. **PostgreSQL schema (forward migration):**
   - `shopping.requests` (external URL, options, quantity, customer, state, revision).
   - `shopping.quotes` (itemized amounts, currency, expires_at, accepted_at, revision).
   - `shopping.purchase_attempts` (idempotent command_id, state `pending`/`confirmed`/`failed`/`unknown`, internal reference).
   - `shopping.hub_receipts` (received_at, condition, photos/evidence reference, operator).
   - Reuse existing `fulfillment` assignment/custody owners for the local leg with explicit group metadata.
2. **Go adapter (`backend/internal/modules/shopping/`):**
   - Validate input and wire limits. PostgreSQL owns atomic lifecycle transitions,
     revision fencing, permissions, and durable recovery.
   - No real external purchase execution.
3. **HTTP contract & generated bindings:**
   - Customer: create request, list/read own requests, accept/reject quote, track stage.
   - Operator: review queue, issue quote, record purchase/reconcile unknown, record hub receipt, create manual grouped local assignment.
4. **Applications:**
   - Customer Expo route (request form, itemized quote review with countdown, stage tracker).
   - Operator Web feature (`apps/operator/src/features/shopping/`) using `useOperatorScopedAccess` and `OperatorWriteScope`.
5. **Verification:**
   - SQL state-machine, concurrency, idempotency and permission tests.
   - Go unit tests for quote math, expiry and unknown-outcome classification.
   - Isolated HTTP/Postman and Real Chrome journeys across Customer and Operator.

## Delivery destination before quoting

Use the existing checkout choice of a saved address or a one-time address.
A map pin is optional. The request owns an immutable destination snapshot.
Its quote and consent bind to that snapshot. The Customer sees the full
snapshot, and sourcing sees only the service area and city. Fulfillment will
own detailed access through its future assignment and custody contract.

### Database

- Migration 299 adds `shopping.delivery_destinations`, keyed by request ID.
  Store the canonical original selection as JSONB, the source address ID and
  revision when saved, the captured area/city IDs and names, recipient, address,
  optional paired coordinates, and the attachment's prior request revision.
  No foreign key points to a mutable saved address. Snapshot rows are immutable.
- `shopping.create_request_with_destination(uuid,uuid,text,text,bigint,jsonb)`
  inserts the keyed request and snapshot atomically. A replay compares the
  original creation fields and original destination selection before looking
  at current address data. A key for a historical request without a snapshot
  conflicts on creation and can be recovered by key.
- `shopping.attach_destination(uuid,bigint,bigint,jsonb)` binds an unbound
  historical draft, quoted or accepted request. It returns the original result
  for the same selection and prior revision, resets state to draft, clears
  current consent and increments revision. It never changes a bound snapshot.
- Capture locks the identity/person, request, saved address if selected, then
  service area and city in that order. Verify ownership, exact saved revision,
  active area and city, bounded text, and paired valid coordinates if supplied.
  One-time addresses are never added to the address book.
- Add a nullable destination request ID to quotes with a foreign key and a
  same-request check. New quotes bind to the snapshot. Quote issue, acceptance
  and purchase lock the request and recheck active area/city with shared locks.
  They reject unbound historical quotes. Retain old quotes and consent history.
- Add the coarse destination to the operator projection and a separate full
  Customer projection. Revoke legacy creation and Customer projection entry
  points from the runtime. No sourcing function returns recipient, street or pin.
- Requests already purchasing or later without a snapshot remain readable and
  cannot be advanced by inventing an address. Route them to authorized recovery
  review. Before purchase, a Customer can cancel a bound request and create a
  new one if its area closes or the destination was selected incorrectly.

### Contracts and applications

- Extend `backend/contracts/http/openapi.json`, regenerate Go and TypeScript
  bindings, and update `backend/internal/modules/shopping/` and the API client.
  `ShoppingDestinationInput` has exactly one variant: saved ID plus string
  revision, or one-time area, recipient, address and optional coordinate pair.
  Creation requires this input. POST `/shopping/requests/{id}/destination`
  attaches it with the expected request revision. Old clients receive 400
  for creation without a destination and can still read historical requests.
- Customer reads include the full snapshot and Operator reads include only
  city/area. Reject unexpected private fields in Operator response validation.
  Operator quote review displays the area. Customer review displays the
  captured address before accepting the quote.
- Update `apps/customer/src/features/shopping/` to reuse the saved-address
  reader, select the default when eligible, support one-time entry using the
  checkout address controls, and show retry, empty and stale states. Legacy
  requests offer attachment when eligible. Load active service areas through
  the existing geography client. Never save a one-time address implicitly.
- Version the creation checkpoint fingerprint. Recover v1 by key first. If no
  request is found, verify the original v1 fields before upgrading the same
  key to a v2 fingerprint including the destination. Preserve both versions
  across reloads. A conflict triggers key readback and explicit review.

### Verification and handoff

- Add `backend/database/tests/shopping_destination_runtime.sql` and concurrent
  sessions in `tools/locked-migrate/shopping_destination_concurrency.py`.
  Cover foreign and changed addresses, deleted addresses on replay, active
  city/area changes, optional pins, legacy attachment, stale quote consent,
  and competing attachment/purchase. Update existing shopping fixtures.
- Extend `packages/api-client/src/shopping.test.cjs` and the assisted-shopping
  HTTP, Postman and Chrome journeys. Verify default and one-time selection,
  lost creation/attachment responses, private projections, and quote reissue.
- Future Fulfillment work must map each shopping request to its own custody
  and delivery outcome within a group reservation. Its authorized handoff must
  validate assignment and current service eligibility before reading the full
  snapshot. The existing Store delivery foreign key cannot serve as that map.
  No Captain access or grouped assignment is enabled by this change.

### Hub intake

Migration 300 binds a new receipt to the confirmed purchase attempt for the
same request. Lock the active operator and grant during the write, then lock
the request. Keep historical receipts without fabricating a purchase binding.
The hub queue requires the hub grant and returns the purchase reference without
the delivery address. The Operator records the condition after reviewing the
reference. A tab scoped checkpoint and the durable receipt support recovery.
