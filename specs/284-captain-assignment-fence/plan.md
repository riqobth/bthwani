# Plan

Fence claims by Captain inside the existing Fulfillment transition and enforce
the invariant with a partial unique index. Preserve the existing order lock,
authorization, vehicle checks and financial reservation order. Verify competing
claims and release in disposable PostgreSQL.
