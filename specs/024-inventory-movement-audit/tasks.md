# Verification

1. Apply migration 66 on a disposable PostgreSQL and prove no new raw inventory privilege. Unchanged stock reads continue to return the same shape and bounded snapshot.
2. Generate the Go and TypeScript contracts and test exact scope, unsigned cursor syntax, duplicates, wrong-Stock cursor, descending order, exact numeric precision and a newer movement inserted between reads.
3. Exercise the existing Merchant Chrome catalogue journey with 24 movements. Inject a temporary older-page outage, retry, reach the opening balance, return to the newest page. Keep the previous unit recount proof valid.
4. Qualify the saved local Postman inventory movement request against the canonical contract where the product collection is run. No cloud account or data sync is needed.

- Add a scoped reservation continuation without changing the current snapshot.
- Reuse the Merchant history interaction and test tied timestamps, intervening
  inserts, unrelated anchors, denial, retry and return to the newest page.
