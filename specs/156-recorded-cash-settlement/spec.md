# Recorded cash settlement
## Outcome
Finance can allocate a verified historical cash handover using captured terms.
Platform Captains retain cash and must not enter the legacy handover flow.
## Requirements
- FR-001 Require matching collection and handover evidence, completed order and captured terms.
- FR-002 Allocate once from clearing, preserving the wallet settlement path.
- FR-003 Reject new legacy platform cash collection and handover.
- FR-004 Expose eligible handed-over orders and authorized receipt readback.
## Acceptance
- AC-001 Missing or inconsistent evidence and conflicting rates fail closed.
- AC-002 Concurrent requests return one balanced posting and original receipt.
- AC-003 Existing platform records remain readable for reconciliation.
## Limits
Platform cash retention, coverage reservation and wallet replenishment remain
separate unfinished work. No real terms or provider activation.

## Evidence

The migration and synthetic SQL fixture qualify recorded handover allocation.
The focused Operator HTTP/browser journey checks concurrent replay, scoped
readback and queue removal. Platform Captain cash collection, coverage and
replenishment remain open under #23 and #55. No production activation.
