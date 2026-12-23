# Plan

Extend the Commerce order snapshot and existing checkout transaction. Serialize
against the Customer lock and compare coordinates on replay. Reuse the
Geography saved-address contract. Project the pair through the authorized Customer order view. Negotiate the new fields at the HTTP boundary.

Store order views omit precise coordinates. The Captain board exposes the pair only to the assigned Captain, with the same
HTTP opt-in. Navigation uses the pin only during delivery custody. Proximity
checks require separate acceptance.

## Alternatives and risks

A live reference to the saved address would change historical destinations
after an edit or deletion. Capture the pair in the order instead. Address-only
navigation remains available for orders without a pin. Precise coordinates are
excluded from Store views and unclaimed or completed Captain tasks. Legacy
checkout recovery refuses pinned commands when the client cannot preserve them.
