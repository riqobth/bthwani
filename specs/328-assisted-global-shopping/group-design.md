# Local distribution design

## Responsibility and reference

Shopping owns purchase, hub receipt, destination and customer stage. Fulfillment
owns group selection, reservation and custody. Finance owns each request's
settlement. The Operator selects one Captain for multiple received requests;
the Captain accepts the group. No automatic nearby offer is made.

The Fleetbase snapshot identified by the historical audit at
`e67d253d2bb9fdf81c69d75800c54e8c1049168d` includes
`platform/packages/fleetops/server/src/Http/Controllers/Internal/v1/OrchestrationController.php`
and `server/tests/Coverage/Manifests/OrchestrationCommitManifestTest.php` under
the same package. Its commit groups orders by vehicle and preserves completed
stops. Adapt that separation of group and individual outcomes. Do not import
code, use its automatic optimizer or assume its authorization is sufficient.
The local snapshot is read only and lacks Git metadata; the revision is from
the audit, not independently verified against the snapshot.

Per-request vehicle reservations conflict with the existing unique active
Captain and vehicle indexes. Store delivery IDs refer to commerce orders.
Reusing either would misrepresent custody. A distinct shopping group is one
reservation; each item has its own custody record.

## Policy and migration

Extend the existing vehicle policy, validator, policy RPCs and contract with
the `shopping` service. Add a policy head at version zero, with no default
rules. Preserve the existing activation prerequisite for Store, ride and
parcel. Shopping assignment requires both the active gate and a published
shopping policy. Only the existing policy publisher may publish it. The
private reservation helper accepts `shopping` with the durable group ID;
the group owner checks and locks the activation gate before calling it.
Keep the shared active Captain and vehicle indexes.

Inventory historical `grouped_assigned` rows in a quarantine table with the
original request, group and person values. Do not require a Captain record or
infer a vehicle. Block new assignments for the person across all services
until authorized physical reconciliation records possession. Add the fence
to the existing task guard even when the activation gate is off. An Operator
with both group and hub grants may record verified hub possession and release
the fence. New assignment still requires verified purchase and hub evidence.
Archive historical delivered values without treating them as verified custody
or settlement. Preserve legacy fields until the replacement and archive are
verified. New request transitions require a matching Fulfillment item.

## Group selection

An active Operator needs the independent `group_assign` grant. Lock identity,
Operator and grant as in hub intake. Select 1 to 20 requests in ascending ID
order, checking each revision, `received_hub` state, verified hub receipt and
current service area and city. A unique active membership prevents overlap.
Store the command ID, actor and exact input; identical replay returns the
original group, changed input conflicts. Capture Captain, vehicle, selection
and identity revisions. The candidate list shows eligible available platform
Captains, their recorded completed Store missions and the source of that count.
It does not infer experience from ratings or select automatically.

The group starts `offered`; no physical custody or vehicle reservation exists.
The selected Captain can decline. Any active group grant holder can cancel
before acceptance, including after the selecting Operator is revoked. Both
release memberships. Acceptance locks the gate first, then group, requests,
Captain and the Captain assignment advisory lock. Lock the legacy vehicle row
before the shared registry advisory lock. Recheck current eligibility and reserve one
vehicle using the captured revisions. A competing service can win the
reservation; the offer remains unaccepted and can be cancelled or declined.
Acceptance moves each request to `grouped_assigned`. No timer transfers custody.

## Physical custody

Each item starts `at_hub`. A hub receiver records release with condition and
the current item revision; the selected Captain acknowledges receipt. The
intermediate `release_pending` state retains the reservation after a lost
reply. Each operation stores its actor, command ID, input and result for exact
replay. A changed command conflicts. Check current service eligibility before
new release and address disclosure. Return remains possible when eligibility
is withdrawn.

After acknowledgement, only the assigned Captain can read the item's private
destination and show its delivery code. Create a distinct code for each active
item. The Customer confirms their own item with the code received at handoff,
using the existing Store proof pattern. A wrong code persists a retry delay
without raising an exception that rolls it back. A code from another item
cannot complete this item. A successful confirmation records actor and time,
clears the code and advances only that request. Exact retries return the
recorded result without exposing the code in logs or other projections.
Proof-bearing commands keep their private proof binding in the private proof
record. The generic replay ledger stores no code; compare the private binding
when replaying. Rate limits apply across command IDs.

Before physical release, the Operator can cancel an item and return it to
`received_hub`. After release, cancellation cannot erase custody. The Captain
can initiate return; a hub receiver records physical receipt and condition.
An authorized hub receiver may resolve an uncertain handoff by recording
verified possession. Keep the item unresolved until that evidence exists.
Only terminal items release membership. Release the group reservation after
every item is delivered or physically returned/cancelled. A disabled Captain
or vehicle hold prevents new handoffs but does not prevent authorized return.

## Finance and acceptance

Expose immutable per-request accepted quote, currency, purchase and custody
evidence to Finance through a scoped contract. Finance must separately bind
approved commercial terms and idempotent postings. Store order settlement
functions cannot settle shopping requests. Unresolved or returned items do
not imply a delivered settlement. Real payout terms and provider activation
remain owner decisions.

Implement in phases: policy and reservation extension; group selection and
acceptance; custody and proof; scoped application journeys; Finance evidence
and settlement. Each phase requires runtime-role SQL, concurrency, replay,
authorization and readback checks before its checkpoint. Verify Operator,
Captain and Customer in Web, and native behavior where required.

### Interfaces and file boundaries

1. Add `backend/database/migrations/00301_shopping_vehicle_policy.sql`. Extend
   the existing policy and reservation constraints and replace their owning
   functions in place. Keep the existing three-service activation test.
   Update `backend/contracts/http/openapi.json`,
   `packages/api-client/src/operations/vehicle-assignment.ts` and the Operator
   and Captain `features/fleet/VehicleAssignmentPanel.tsx` service lists.
   Start unpublished policy drafts empty. Review vehicle types, document
   types, expiry rules, time zone and ride classes explicitly before publishing.
   Preserve the current rules when editing a published policy.
   Serialize document submission and review against eligibility checks with
   the existing registry lock. Only the latest document for a binding counts.
   Regenerate Go and TypeScript bindings; test policy publication, old
   activation behavior and reservation rejection without the shopping policy.
2. Add a group migration, runtime SQL and concurrency fixtures in
   `backend/database/tests/` and `tools/locked-migrate/`. Group and item
   records live in Fulfillment. The item stores request ID, group ID, revision,
   custody state and active membership. Events store actor, command and
   timestamps; proof codes stay in a private table. Lock group then requests in
   ascending order, with activation locked before Captain, legacy vehicle and
   registry locks. Use `shopping.require_active_destination` for area and city
   locks. Scope commands by actor and UUID and compare canonical input and
   the private proof binding before replay.
   Reject stale revisions with a conflict. Archive legacy delivered records
   before removing the obsolete Shopping columns and writer.
3. Add `GET /operator/shopping/group-candidates`,
   `POST /operator/shopping/groups` and
   `GET /operator/shopping/groups`. Creation carries command ID, Captain ID,
   vehicle ID, selection and identity revisions, and request ID/revision pairs.
   Add Captain group list and accept/decline endpoints. Cancel is an Operator
   command. All writes carry command ID and expected revision. A replay returns
   the original result; conflicting input returns 409, revoked access 403.
   Use the existing Shopping HTTP adapter and typed client for scoped calls.
   Add Operator selection and Captain acceptance under their shopping features.
4. Add item release, receipt, return and cancellation commands to the same
   group adapter. Release requires the hub grant; receipt requires the
   selected active Captain. Return receipt requires the hub grant. For an
   uncertain release, record the hub's verified possession before releasing
   membership. A Captain cannot cancel an item already released. Add Customer
   confirmation with the per-item code and a bounded retry response. Update
   `apps/customer/src/features/shopping/GlobalShoppingScreen.tsx` and the
   Captain and Operator shopping features. Never include proof codes in logs,
   group events, Operator projections or another Customer's response.
5. Finance reads verified per-request evidence by a private scoped contract.
   Capture the accepted quote revision and exact currency and amounts. Add
   Finance-owned authorized terms and unique postings before settlement. Test
   duplicate posting, unknown outcome and return independently. Until terms
   are approved, show settlement as pending and do not create a posting.

## Implemented evidence boundary

Migrations 302–304 replace the old unverified assignment writer. Historical
group and delivery values are archived. A new physical hub attestation can
bind a unique confirmed purchase to a receipt while retaining the previous
receipt in the private archive. Missing commercial evidence remains visible as
`legacy_hub_unverified` in the paged Operator queue. Customer confirmation of
an old delivery remains distinct from a verified group delivery.

Finance reads immutable custody events by event ID, including each return
after a subsequent offer or decline. Each result binds the accepted quote,
confirmed purchase and hub receipt. Delivered events require customer proof;
returned events carry `not_delivered`. Neither result posts money. The
existing active Operator read policy applies to this read-only Finance view;
write authority and commercial terms remain separate.

The group design used the audited Fleetbase revision and paths above, existing
BTHWANI ownership and the existing Store delivery proof pattern. Shopify and
other alternatives do not replace the local custody owner. The fresh review
identified the need to preserve returns across regrouping, rebind old receipts
and reject missing monetary fields; regression checks cover each case.
The host provided one fresh read-only reviewer for this finance increment.
The full five-phase EGM protocol was not separately completed.

Qualification uses the real PostgreSQL runtime role, concurrency fixtures,
authenticated HTTP, local Postman and Chrome. The Chrome walkthrough covers
Operator selection, Captain receipt and Customer confirmation with lost
responses, plus a physical return. Local Postman covers 13 requests and 24
assertions. Native checkpoint storage is exercised with simulated platform
adapters; no authorized Android device was connected. Native device
acceptance and Finance posting remain open.
The full isolated PostgreSQL migration and concurrency qualification passed
644 checks in approximately 503 seconds, including the shopping group and
vehicle policy fixtures, lock interruption, replay and cleanup. The integrated
shopping qualification passed 74 checks in approximately 34 seconds and removed
its owned runtime resources.
