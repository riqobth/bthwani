# Vehicle inspection reports

## Outcome

Advance #55 with a Captain's recorded vehicle observations and an Operator's read-only view of recent reports. A report records what the Captain observed, and does not certify roadworthiness or change dispatch eligibility.

## Design

Fulfillment stores immutable reports with the vehicle identity and revision at submission. The Captain submits against the displayed vehicle revision. A request UUID identifies the original operation, so retrying after an unknown outcome returns the original report when the input matches. A changed vehicle or mismatched retry conflicts. Operators can read recent reports with current authorization. No automatic work order or safety policy is inferred.

## Decomposition and acceptance

1. Add private report storage and scoped functions with revision checks and replay.
2. Publish the HTTP contract and integrate Captain submission and Operator readback.
3. Verify authorization, identity snapshots, duplicate and concurrent requests, failures and recovery in SQL, HTTP and browser journeys.

## Reference decision

The local Fleetbase-derived platform at `e67d253d2bb9fdf81c69d75800c54e8c1049168d`
uses `packages/fleetops/server/src/Models/InspectionSubmission.php` for vehicle,
driver, form and result relationships. The upstream
[inspection guide](https://fleetbase.io/docs/fleet-ops/maintenance/inspections/overview)
also describes follow-up work orders. BTHWANI can record observations against its
existing vehicle identity first. Configurable forms, automatic work orders and
dispatch decisions require their own product rules. No reference code is imported.

## Recovery and dependencies

The Captain retains the original command until its outcome is known. Web uses
tab-scoped session storage and native apps use device SecureStore. A retry
reuses the same request UUID and revision. Corrupt drafts require an explicit
confirmation after the recent reports have loaded. Reports are immutable.

The Captain uses [Expo Crypto SDK 58](https://docs.expo.dev/versions/v58.0.0/sdk/crypto/)
for UUID generation. The installed Expo SDK lists `~58.0.9` as compatible.
The pinned `58.0.9` package declares MIT and its registry integrity is recorded
in the lockfile. No new permissions or external service are needed.

Document and inspection panels use distinct React keys even when a vehicle
revision equals the Captain ID. The browser journey checks that only one
document panel is present after vehicle updates.
