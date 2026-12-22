# Consistency review

Existing v170 shipment allocation resolves partial quantities in expiry order.
Physical receipt may select another lot. Resolve the selected lot under the
same shipment lock and reject an ambiguous request without a selection.
Preserve the original intent for historical replay before checking ambiguity.
The untracked remainder is the outstanding shipment quantity minus recorded
lot balances. No lot identity is inferred for that remainder.

## Acceptance evidence

PostgreSQL qualification passed 486 checks in approximately 339 seconds,
including competing resolutions and exact replay. Chrome and HTTP passed
44 checks, including selection, lost-response recovery and durable readback.
Postman passed four requests and 16 assertions. Four targeted SQL mutations
were detected. Live and fast checks and Merchant and Customer Web builds
passed. The first browser run found a stale bundle and the first live check
found a manifest path error. Both were corrected before the successful runs.

The scoped review also identified a separate existing defect in aggregate
counts on tracked stock. That responsibility needs correction under #24.
