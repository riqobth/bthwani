# Implementation plan

1. Add a forward migration for independently provisioned per-Store grants,
   explicit revisions and append-only publication receipts. Remove the
   unversioned writer. Existing rows retain their rates at revision one.
2. Enforce active Operator and scoped grant under share locks in Finance.
   Serialize each Store update and request identity, check prior receipt and
   expected revision, then write the setting and receipt atomically.
3. Expose versioned policy list and command through the existing Finance HTTP
   owner. Preserve the old read contract and regenerate SQL and OpenAPI
   bindings. The Operator policy workspace retains the original request for
   recovery and uses fresh readback.
4. Exercise the migration, owner and consumers with isolated synthetic data.
   Cover permission revocation, concurrent commands, replay and stale input.
