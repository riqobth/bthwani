# Design review

A recipe is a shortcut to existing offers. Group physical demand before calculating capacity. Never reserve on publication or when adding to a cart. Existing checkout owns the final price review, stock locks and reservation.

A publication receipt must preserve the original acknowledgement even after later changes. A stale command must not overwrite a newer decision. Public reads must respect Store publication and current component availability.

The 100x verification approach uses real PostgreSQL concurrency and replay probes and cart behavior tests. Fresh-context review requires additional authorization and is unavailable in this session.

## Verification

The isolated PostgreSQL fixture covers owner denial and revocation, stale and changed commands, publication and withdrawal, shared stock capacity, and unchanged inventory before checkout. Checkout of the components reserves the shared physical stock once and replays without another reservation. The concurrent PostgreSQL probe confirms that a second publication at the same revision waits and is rejected.

The full migration verifier passed 381 checks through v187. The added concurrency and checkout probes passed separately in isolated PostgreSQL. The Merchant and Customer Chrome journey covered a lost publication response, reload, exact retry, public discovery, cart addition and withdrawal. Go, client, Web exports, check:live and check:fast passed.

The 100x review used real database concurrency and cart tests. Fresh-context review was unavailable under the current agent authorization. Prepacked assembly and independent bundle pricing remain outside this increment.
