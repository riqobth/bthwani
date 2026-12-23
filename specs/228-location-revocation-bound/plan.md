# Plan

Extend Fulfillment's existing order-locked revocation functions. Use a
sentinel to fence new starts after the bound is reached. Keep scoped stops
idempotent and preserve legacy stop behavior. Exercise the limit and a seeded
defect in disposable PostgreSQL.
