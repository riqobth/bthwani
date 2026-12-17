# Branch pickup verification

1. Prove additive PostgreSQL migration on retained synthetic data. No old order is assigned a branch and no balances change.
2. Regenerate HTTP clients and SQL queries from canonical sources. Test matching request UUID, revision, method, owned reads, denied stale options and exactly one stock reservation.
3. Use the real Merchant and Customer Chrome apps to publish an eligible address, choose it, revoke it during review, require explicit selection when restored, and compare Customer receipt with Merchant order.
4. Revoke publication after checkout. Replaying the confirmed purchase returns the original snapshot; a new purchase with the retired option is rejected before reserving.
