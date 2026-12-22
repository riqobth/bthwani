# Stock count approval history

An authorized Store owner can reopen the count history for a central or branch
stock location. Each entry shows the expected and physical quantities, signed
difference, reason, approver and time. Include counts made through shared
offers backed by the same stock. Lot counts identify their lot when recorded.

Read only recorded approvals; historical counts without approval evidence
remain in movement history. Use bounded cursor pages and retry failed reads.
Do not change stock or expose another Store's records.

The existing movement history has no approval evidence and covers central
stock only. Extending it would mix distinct location scopes. Read the
Inventory approval records directly through a scoped projection instead.
