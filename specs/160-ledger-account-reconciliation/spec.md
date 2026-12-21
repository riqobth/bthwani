# Ledger account reconciliation

## Requirements
- FR-001 An authorized Operator can compare an account's recorded balance with its immutable postings in one database snapshot.
- FR-002 Report currency discrepancies separately and exclude other currencies from the posted sum.
- FR-003 Preserve exact amounts as decimal strings and never change balances during reconciliation.
- FR-004 Allow explicit refresh and report unavailable data without presenting a match.

## Acceptance
- AC-001 Verify matching, differing and currency-mismatched accounts, access checks and no writes.
- AC-002 Verify exact large and negative amounts through the API and client.
- AC-003 Verify Operator account selection, failure, retry and refresh in a browser.
