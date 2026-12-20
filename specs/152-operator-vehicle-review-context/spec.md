# Operator vehicle document review context

## Outcome

Advance #55 by showing the vehicle identity beside each document in the Operator review list. A registration or insurance number alone does not establish which vehicle is being reviewed.

## Design

Fulfillment returns the document and vehicle identity in one read-only database snapshot. The existing document endpoint remains unchanged for existing consumers. The Operator workspace uses the new list and retains the existing revision-checked review action. Vehicle identity changes invalidate the document revision, so a review from an older list conflicts. Driver licenses remain associated with the Captain.

## Decomposition and acceptance

1. Add a private, scoped SQL function and an authenticated Operator HTTP contract for the combined read.
2. Validate the combined response in the client and display the plate, type and model beside each vehicle-specific document.
3. Verify authorization, consistent identity, stale review handling, empty lists and actual browser interactions. Do not introduce dispatch policy or import upstream code.

## Reference decision

The local Fleetbase-derived platform at `e67d253d2bb9fdf81c69d75800c54e8c1049168d`
binds inspection submissions to a vehicle and driver in
`packages/fleetops/server/src/Models/InspectionSubmission.php`. The upstream
[vehicle guide](https://fleetbase.io/docs/fleet-ops/resources/vehicles/overview)
also describes vehicle-specific history. BTHWANI reuses its own document review
and vehicle records, with a consistent read of both. The separate endpoint
preserves the previous response contract. No external code or assets are imported.

## Verification

The real Operator browser journey displays the plate with the insurance document,
then verifies that a vehicle change refreshes the context and rejects a stale
review. The desktop RTL view was visually inspected with synthetic data.
