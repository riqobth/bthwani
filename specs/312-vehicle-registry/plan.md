# Plan

## Registry and migration

Add a provisional vehicle registry, immutable Captain association, permanent
identity key, revisioned preference, private snapshots and command receipts.
Import legacy vehicles as pending and synchronize every legacy vehicle write.
Do not infer physical identity from a plate or historical hold. New changes
to imported records synchronize the legacy projection and preserve existing
document invalidation behavior. Retain every existing task and hold path.

## Review and security

Require active Captain ownership for writes and active Operator status plus
an independently provisioned registry-review grant for review. Review a
trusted namespace/reference pair. Prevent the same permanent key from being
verified twice. Mark duplicates only with matching canonical evidence. Keep
raw references private and do not expose other Captains' canonical IDs to
Captains. No self-grant or production seed.

Serialize registry writes under a shared application lock. A legacy writer
locks its vehicle row before the registry lock. New edits of imported rows
take that same legacy row lock first. Other registry operations take only the
registry lock and never acquire task or legacy vehicle locks afterward.
Validate expected revisions and request identity within the transaction.
Read lists and preference under the shared registry lock.

## Contracts and verification

Integrate bounded registry APIs with Captain registration, editing and
preference, and Operator authorized review. Use generated Go/TypeScript
contracts. Verify actual SQL privileges and execution, replay, concurrent
writers, legacy synchronization and browser recovery. Verify old task and
hold contracts remain unchanged. Record acceptance evidence and gaps in
#55, #56 and #57.

## Follow-on

Slice 313 owns vehicle-scoped holds, captured assignment identity, common
reservations, reconciliation of unknown legacy history, all Store/ride/parcel
assignment paths and versioned service policies. It must preserve custody,
finance and recovery and must verify concurrent claims before activation.
