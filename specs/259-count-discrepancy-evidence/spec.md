# Stock count discrepancy evidence

An authorized Store owner reviews the expected and physical quantity and
explicitly approves the count with a reason. Inventory records the actor,
reason and signed difference with the count receipt. No automatic approval
is introduced without an authorized policy and limits.

Central, branch and lot counts use the same evidence rule. Existing receipts
remain unchanged and can be replayed without a reason. New requests without
evidence cannot change stock. Conflicting retries and stale bases fail safely.

## Alternatives and risks

Continuing to accept counts without reasons loses accountability. A separate
stock writer would duplicate locking and lot rules. The existing Inventory
writers remain responsible for adjustments; the approval boundary records
the reason and actor atomically and fences even matching counts.

Automatic approval requires a configured policy and authorized limits. Until
those exist, the authorized Store owner explicitly reviews every count. A
stale movement or changed retry requires a fresh review. Historical counts
retain their original receipts and do not acquire invented approval evidence.
