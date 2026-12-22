# Acceptance review

The existing inventory assembly function owns the command, stock movements,
lot consumption and replay. Branch stock uses a child row and lot identity
continues to belong to the root. The new function locks roots before children,
validates all sources before writes and records the location in the receipt.
The central entry point delegates to the same function.

The design review identified root versus child lot provenance, location in
replay identity, and preserving central requests. The implementation and
fixtures cover each. A missing branch input fails without creating output stock.
The branch is checked under a shared lock and disabled branches reject new work.
A previously committed command can still be replayed after disabling a branch.

Focused PostgreSQL fixture and real HTTP/Chrome journey passed. The browser
journey dropped a successful reply, reloaded and retried the original command.
Concurrent HTTP commands competing for the final lots produced one success and
one conflict. Go inventory and HTTP tests, Merchant typecheck and web export
passed. The saved Postman collection passed 4 requests and 16 assertions against
the real API. The 100x sampled client validation check caught 8 of 8 planted edits
with seed 1. These checks do not establish native device acceptance.

The full locked migration suite passed 523 checks in 359.7 seconds, including
v232 preservation, lock contention and interruption recovery. Live and fast
checks passed. The owning issue records the outcome. CodeRabbit requires external source disclosure and was not run without
authorization. The review used local code inspection, a fresh design review
and real PostgreSQL and HTTP checks. Graphify was unnecessary because native
navigation traced the ownership and call paths.
