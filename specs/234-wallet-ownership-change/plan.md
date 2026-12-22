# Plan

Reuse Finance's provider reference and existing Customer top-up evidence.
Add versioned approved bindings and immutable requests and decisions.
Serialize changes with the Customer lock. Verify an explicit synthetic Finance
review grant and current Operator status at the owning SQL operation. The
provider adapter reads authenticated synthetic ownership proof before approval.
Retain historical ownership and reconcile original requests after lost replies.

Fleetbase Ledger at `c1c79e1ae4bd7d4a8cd2eaf3abfa144e70e8c31a` provides
provider transaction references in `server/src/Models/GatewayTransaction.php`
and origin tracking in `server/src/Services/InvoiceService.php`. The inspected
responsibility does not establish BTHWANI's staff approval workflow. Retain
BTHWANI's Finance and identity authorities without importing code.

## Consistency analysis

- Customer and Operator contracts use the same immutable request identity and
  bounded decision reason. The reviewer grant is checked again at the write.
- Provider proof must match the requested subject, provider and wallet and
  remain valid at approval. Approval and the new binding version commit together.
- Person locking serializes requests, decisions and new transfers. Existing
  transfers retain their original owner through settlement and replay.
- Both applications recover from durable receipts. Operator review keeps the
  original decision across unknown outcomes and permits a new decision only
  after a definitive rejection and a pending readback.
- This increment uses synthetic provider evidence and owner-provisioned review
  grants. Real provider activation and other roles remain outside this scope.
