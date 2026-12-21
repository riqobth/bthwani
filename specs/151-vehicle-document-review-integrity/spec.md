# Vehicle document review integrity

## Outcome

Advance #55 by preventing a vehicle registration or insurance review from surviving a change of vehicle identity. The driver's license remains associated with the Captain.

## Design and scope

Fulfillment owns the vehicle and document revisions. A change of type, plate or make/model invalidates vehicle-specific reviews and advances their revisions in the same transaction. A color-only change preserves those reviews. Preserve the previous review state and note in a private history table. Existing records have no evidence binding their review to a particular vehicle, so require a new review after migration and preserve their prior state.

Document writes and reviews lock the vehicle before the document. Vehicle updates already lock the vehicle. This ordering serializes changes and rejects stale review revisions. No automatic dispatch policy or new document storage is introduced.

## Decomposition and acceptance

1. Add a forward migration for review history, invalidation and lock ordering without modifying earlier migrations.
2. Verify existing records, vehicle identity changes, color edits, license preservation, stale reviews and authorization in PostgreSQL.
3. Exercise concurrent updates and verify the existing consumers receive pending state and conflict responses. Retain historical evidence and private table access.

## Reference decision

The local Fleetbase-derived platform at `e67d253d2bb9fdf81c69d75800c54e8c1049168d` contains
`packages/fleetops/server/src/Models/FleetVehicle.php`,
`InspectionSubmission.php` and `MaintenanceSchedule.php` in the same Models directory.
The first models fleet-to-vehicle membership, while inspection submissions bind a vehicle and driver and maintenance schedules bind a subject and due thresholds. These are separate responsibilities. BTHWANI currently has a single Captain vehicle record, so the smallest correction binds review validity to changes of that record. Fleet membership, inspection and preventive maintenance remain separate capabilities for #55. No reference code or assets are imported.

The upstream [Fleet-Ops vehicle guide](https://fleetbase.io/docs/fleet-ops/resources/vehicles/overview)
and [maintenance overview](https://fleetbase.io/docs/fleet-ops/maintenance/overview)
describe separate vehicle, inspection and maintenance histories. They support the ownership distinction. The upstream [Fleet-Ops repository](https://github.com/fleetbase/fleetops)
is a research reference only. No upstream implementation or license is assumed for this change.
