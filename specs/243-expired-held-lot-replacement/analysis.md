# Consistency review

The reservation quantity includes implicit untracked units. Replace only the
recorded expired part, using recorded eligible lots at the same stock location.
Return expired allocations to their own balance after taking replacements.
Total availability stays constant while saleable availability decreases.
Bump offer revisions for affected roots. Preserve original allocations in the
receipt. Lock order, root stock, located stock and reservations in that order.
A committed delivery blocks replacement. An unclaimed offer can remain open. Guard at custody transfer,
allowing delivery completion after a later expiry. Unknown responses retry the
same revision. The normal order revision fences other changes.

## Review and verification

An independent review confirmed order/root/location/reservation lock order,
active owner authorization, and the need to check expiry before custody.
The existing fulfillment wrapper retains its authorization and finance paths.
The pickup guard returns a conflict through the fulfillment HTTP handler.

The bounded 100x mutation check detected 3 of 3 targeted defects in tracked
quantity enforcement, preparation guarding and retry replay. PostgreSQL tests
cover shortage rollback, foreign access, custody, release and concurrent
retries. The Merchant Chrome journey covers confirmation and a lost reply.
Postman checks replay, denial and stale revision against the real HTTP contract.

Existing design tokens and Merchant controls were retained. The interface
reuses the order review and confirmation pattern, with Arabic labels and
explicit guidance for committed deliveries. Native device acceptance remains
unverified. Graphify was unnecessary for the directly traceable ownership path.
External CodeRabbit disclosure was not authorized.
