# Plan

Extend checkout with an optional saved address ID. Validate and bind it in the
same transaction as order creation, retaining only the historical identifier
without a foreign key to the deletable address. Read preferences only by joining
the address to the order customer. Preserve idempotency across deletion.
Verify ownership, concurrent edits, replay, deletion and browser selection.
