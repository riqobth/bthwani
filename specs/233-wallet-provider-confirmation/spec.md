# Confirmed Customer wallet top-ups

[Finance #23](https://github.com/riqobth/bthwani/issues/23) owns the ledger.
Credit the full confirmed external transfer to the Customer liability ledger.
Record provider fees separately against the platform and reconcile net
provider proceeds. The provider and original reference identify one transfer.
A duplicate or delayed confirmation cannot credit it twice.

For local synthetic providers, Finance Operators can reconcile a transfer by
reference. Customers can read only their own receipt. Pending and failed
transfers create no credit. Mismatched evidence is rejected. An unknown
response can be recovered by the original reference, including after a
provider restart once a terminal receipt has been recorded.

Acceptance includes exact amounts, balanced postings, supported balance
bounds, immutable intent, concurrent confirmations, authorization and
recovery in the affected applications. No real provider, fee schedule,
currency policy or production activation is approved by this work.
