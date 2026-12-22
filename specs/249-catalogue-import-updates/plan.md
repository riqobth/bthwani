# Plan

Extend the existing job command with an optional reviewed update target.
Use migration 224 to validate it and call catalog.update_item inside the
same transaction as the job cursor. Preserve creation jobs and receipts.
Expose explicit selection and before/after values in Merchant. Verify stale
revisions, tracked stock, authorization, retries, and browser approval.
