# Verification

- Qualify the migration on preserved data and check that the runtime can call only the scoped read, not read the journal table itself.
- In disposable PostgreSQL with synthetic terms, prove an unauthenticated or non-Operator request cannot read the receipt and an uncommitted order does not acquire a receipt on GET.
- In actual Operator Chrome, cancel before posting; then confirm once while dropping the reply and failing the first exact read. Recover the original journal entry with GET only and prove one settlement posting and a balanced ledger.

In Operator Chrome, drop the response to a committed synthetic wallet credit, reload the page, reject a changed amount without a write, then explicitly retry the original exact request ID. Verify one journal entry, one credit and balanced postings.
