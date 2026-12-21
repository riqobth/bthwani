# Design review

The most important invariant is that source stock decreases by the aggregate component demand and a distinct output stock increases by the assembled count. Never treat the same physical identity as both input and output. Existing tracked lot balances are not consumed by this first contract.

A receipt binds the Store, recipe, output, quantity and actor to one request identifier. Exact retries return the original receipt before checking mutable stock. Changed retries conflict. Stock locks follow the same stable ordering as checkout.

Fresh-context review is unavailable without authorization for additional agents. Use the 100x verification guidance and real PostgreSQL concurrency and rollback probes. Record remaining limits with the owning issue.
