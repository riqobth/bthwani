# Verification tasks

| Step | Exercise | Expected evidence |
| --- | --- | --- |
| T01 | Run [locked migration verification](../../tools/locked-migrate/verify.py) with [store delivery sources fixture](../../backend/database/tests/store_delivery_sources.sql). | Existing rows default to both sources enabled, disabling both fails (`-3`), new orders for a disabled source fail (`-1`) with zero stock mutation, and committed orders still replay. |
| T02 | Regenerate sqlc and OpenAPI consumers; run Go tests for `merchants`, `commerce`, and `fulfillment` plus [client tests](../../packages/api-client/src/product-client.test.cjs). | Legacy omission, opt-in projection, validation errors, and malformed responses are covered. |
| T03 | Exercise Chrome E2E in `verify_dev.py --runtime-only` with Merchant disabling `store` delivery, Customer seeing only `bthwani`, raw API `'store'` order returning 409, and Merchant re-enabling. | All runtime and browser checks pass with zero page errors at mobile and desktop viewports. |
