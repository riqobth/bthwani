# 205 — Authorized Vehicle Safety Holds and Assignment Enforcement

**Issue:** #55 (`Complete Store fulfilment, dispatch and fleet operations`)
**Authority:** [PRODUCT](../../docs/PRODUCT.md) (lines 87–91), [BTHWANI-PRODUCT-AUDIT.ar.md](../../docs/BTHWANI-PRODUCT-AUDIT.ar.md) (decisions 54 & 109)

## Problem Statement

`fulfillment.captain_vehicles` stores profile/document verification state (`pending`, `verified`, `rejected`).
`fulfillment.vehicle_inspection_reports` stores immutable observations only.
`fulfillment.captain_maintenance_reminders` stores private optional reminders only.

Previously, there was no canonical, Operator-authorized **vehicle safety hold** record separate from verification, inspection, and personal reminders, and `fulfillment.transition` did not check vehicle safety eligibility when evaluating available captains (`request`), claiming an offered order (`claim`), or authorizing handover (`authorize`).

## Requirements

1. **Separate safety decision**:
   - Store authorized vehicle safety holds in `fulfillment.vehicle_safety_holds`.
   - Only an active Operator (`operators.operators.state = 'active'`) may place or release a safety hold.
   - Placing a hold requires: non-empty `request_id`, `captain_person_id`, exact `expected_vehicle_revision`, non-empty trimmed `reason` (max 500 chars, no control chars), and non-empty trimmed `return_conditions` (max 500 chars, no control chars).
   - Releasing a hold requires: non-empty `request_id`, `hold_id`, exact `expected_vehicle_revision`, and non-empty trimmed `release_note` (max 500 chars, no control chars).
   - At most one active (`released_at IS NULL`) safety hold per captain vehicle (enforced by a partial unique index).
   - Idempotent replays with matching parameters return the existing record; conflicting parameters with the same `request_id` raise `40001`.
2. **Account independence & reminder independence**:
   - Placing a safety hold never modifies `fulfillment.captains.active` or `fulfillment.captain_vehicles.verification_state`.
   - Setting or clearing a `fulfillment.captain_maintenance_reminders` row never creates or releases a safety hold and never affects `fulfillment.transition`.
3. **Revision-safe enforcement**:
   - Placing or releasing a hold locks `fulfillment.captain_vehicles` `FOR UPDATE` and rejects a stale `expected_vehicle_revision` with `40001`.
   - If a captain updates their vehicle (`upsert_captain_vehicle`), the active hold remains active until explicitly released by an authorized Operator.
4. **Canonical dispatch enforcement (`fulfillment.transition`)**:
   - `request`: excludes captains with an active safety hold from the eligible-captain existence check.
   - `claim`: locks the claiming captain's `fulfillment.captain_vehicles` row `FOR SHARE` and denies assignment (`0`) if an active safety hold exists.
   - `authorize`: locks the assigned captain's `fulfillment.captain_vehicles` row `FOR SHARE` and returns conflict (`-1`) if an active safety hold exists before handover custody.
   - `pickup` and `receive`: remain allowed so existing custody is handled safely and never stranded.
   - Captains without a row in `fulfillment.captain_vehicles` remain unaffected by this check (preserving existing baseline journeys).
5. **History & least privilege**:
   - Released holds are retained as immutable history (no delete/truncate via `scope_runtime`).
   - Direct table access revoked from `PUBLIC` and `scope_runtime`; access is exclusively through `SECURITY DEFINER` functions with `SET search_path = pg_catalog`.
