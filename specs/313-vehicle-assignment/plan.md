# Assignment integration plan

## Ownership and contracts

Use one private Fulfillment reservation ledger with unique active Captain,
vehicle and task indexes. A task may be reassigned, so its immutable history
is unique by task kind, task ID and claim revision. Store the returned
reservation ID on the owning task. Do not reuse a released reservation. Keep a separate immutable
service policy version and head per service. Publication uses an explicit
permission and expected version. The policy owner supplies the allowed types,
class mapping and required vehicle-bound evidence. Reserve never invents
policy values. Keep existing legacy decisions independent.

Proposed private SQL contracts for review before implementation

- `fulfillment.reserve_vehicle_assignment(kind text, task_id bigint, claim_revision bigint, captain bigint, vehicle bigint, selection_revision bigint, identity_revision bigint) -> jsonb`
  validates current evidence and policy, inserts the immutable binding and
  returns its receipt. Repeating the same task, claim revision and binding returns the original
  receipt. A conflicting binding fails. The receipt includes the reservation
  ID and policy version. Store its ID in the task in the same transaction. Callers must already own their task
  row and have checked actor authorization and consent.
- `fulfillment.finish_vehicle_assignment(kind text, task_id bigint, reservation_id bigint, outcome text) -> void`
  records a definitive owner-approved release. Repeated identical release is
  harmless. Reject conflicting outcomes and mismatched task IDs. A stale
  release must never release a later assignment. Do not grant either helper to
  scope_runtime. Only owning transition functions invoke them.
- `fulfillment.place_registered_vehicle_hold(subject uuid, request_id uuid, vehicle bigint, identity_revision bigint, reason text, return_conditions text) -> jsonb`
  and `fulfillment.release_registered_vehicle_hold(subject uuid, request_id uuid, hold bigint, expected_revision bigint, note text) -> jsonb`
  require an explicit safety grant, current authorization before replay and
  immutable attributable history. Reject stale revisions and conflicting
  requests. A release cannot mutate another hold.
- `fulfillment.publish_vehicle_service_policy(subject uuid, request_id uuid, service text, expected_version bigint, policy jsonb) -> jsonb`
  requires a separately provisioned policy grant, validates the complete
  service-specific schema and records an immutable version. No default grants
  or policy values. Define the exact evidence schema with each service owner
  before publishing or activating.

These are private implementation contracts. HTTP adapters must authenticate
subjects and delegate authorization to the owning SQL functions. Expose
bounded, revisioned Captain and Operator reads. Keep raw identity references
private. Add explicit typed input fields to the owning claim/accept contracts
and targeted offer projection. Require the captured binding after cutover.

## Locks and transaction boundaries

Create one activation gate row. Every new assignment and targeted offer
takes a share lock on the gate before the existing owner locks, including
legacy entry points. Activation takes an exclusive lock on the gate, checks
its prerequisites and inventories committed active assignments and holds
before changing the gate. The gate remains locked until commit. This prevents
a pre-cutover claim from committing after the inventory. Read the gate again
inside the owner transaction; old API wrappers may supply no binding only while
the gate is inactive. Database guards reject unbound post-cutover writes,
including calls already executing an old function body during migration.
For every new assignment, verify the task's reservation ID matches its kind,
ID, Captain and claim generation. Only a task inventoried as active at the
fence may progress without a reservation ID. Reject changing the Captain,
clearing the pointer or manufacturing a grandfathered task. Inventory does
not take task locks while holding the exclusive gate.
Include active legacy Store assignments, rides and parcels, including parcel
exceptions. Keep unknown bindings blocked for their Captain until all original
active obligations end or authorized reconciliation establishes the binding.

Preserve each owner's existing order for task and Captain locks. Store locks
the order before checking the Captain; Mobility and Logistics currently lock
the Captain before the task. These owners do not lock one another's tasks.
After their existing locks, take the legacy vehicle row for share when present,
then the registry advisory lock `pg_advisory_xact_lock_shared(81312,1)`.
Read selection, registry identity and holds under this lock. Registry edits
and registered-vehicle hold writes use the exclusive registry lock. Reject
identity-field edits to any actively reserved vehicle, including legacy edits
through the synchronization trigger. A hold is keyed by permanent vehicle ID
and survives identity revisions. Changing preference never changes a capture. Legacy
hold writers lock the legacy vehicle row for update before changing the hold.
Their locking remains compatible. Do not acquire a legacy vehicle or task lock
after the registry lock. Policy publication locks its service head for update,
while assignment takes a share lock on that head. Acquire policy head after
registry. No publication path acquires a task or registry lock. Release paths
retain the owner task lock and then lock only their reservation row. Policy
versions are captured at acceptance. A later publication governs new claims;
an explicit hold blocks pre-custody authorization without rewriting the
captured policy or preventing existing custody recovery.

Acquire the reservation before any COD reservation or other financial effect.
All writes and the owner's transition commit together. Unique indexes protect
concurrent claims at stronger isolation. On a failed conditional Store update
use the existing COD release behavior and roll back the new reservation.
Release only in the owning transition after its terminal checks. Never hold
the registry lock while calling a path that locks a legacy vehicle. Verify
actual lock interactions with concurrent PostgreSQL sessions.

## Cutover and recovery

1. Add ledger, safety and policy storage without activating new eligibility.
   Preserve all legacy functions and task rows. Provision no grants.
2. Implement vehicle-bound evidence and explicit service policy publication.
   Missing evidence or policy must fail closed for new work. Keep old person
   holds enforced. Make authorized reconciliation of legacy records explicit.
3. Wire all Store, ride and parcel new assignment paths plus relevant release
   paths. Keep legacy function signatures as wrappers around the gated
   implementation. An inactive gate delegates to existing behavior. An active
   gate requires the explicit vehicle binding and rejects wrappers without it. Protect any direct state-changing path with database guards. Include
   targeted offers and compatibility endpoints. Establish an activation
   fence shared across all three domains. Before activation legacy paths
   continue their existing behavior. After activation old clients receive a
   recoverable conflict when they omit binding fields, and no path can
   bypass the common fence. Do not partially activate services.
4. Snapshot and inventory active legacy tasks and holds at the fence.
   Serialize activation against new assignments. Record unknown identities
   as unknown and block affected new Captain assignments. Do not manufacture
   historical bindings or release obligations. Require authorized reconciliation
   or completion/release under the original owner before unblocking. Resolve
   potentially matching physical-vehicle holds through authorized evidence
   before allowing the affected vehicle; a plate is never proof.
5. Enable only through separately authorized activation after policy,
   grants, reconciliation and integrated acceptance exist. Forward recovery
   retains all reservations and effects. Disabling new assignments cannot
   disable custody completion or reconciliation. An unknown response is
   resolved by the owning task readback and captured binding, with original
   request identity where supported. Never compensate financial effects from
   a UI timeout.

## Source boundaries

Existing Store transition and fence are in 00251; Store targeted selection
is in 00178. Ride transition and fare consent are in 00203. Parcel transition
and exceptions are in 00198, resolution in 00199 and confirmation in 00192.
Legacy holds are in 00176 and transport enforcement in 00177. Registry is in
00277. Parcel policy 00274 illustrates versioned publication. Reuse each
owner's existing transition and public projection instead of rewriting
financial, custody or consent behavior. Check for later replacements before
editing. The authoritative implementation file list must be refined against
the current checkout before each implementation checkpoint.
