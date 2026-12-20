# Plan
Fulfillment owns fuel reports and uses the existing active Operator authorization boundary. Capture the current vehicle revision under a lock. Store integer quantities and preserve immutable history.

The local FleetOps reference at a672cd15f38199ae8f32e392a54e08c24999613f, server/src/Models/FuelReport.php and FuelProviderTransaction.php, distinguishes manual reports from provider transactions. This increment covers manual reports. Provider connections and reconciliation remain unimplemented. No code is imported.
