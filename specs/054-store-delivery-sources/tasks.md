# Verification tasks

| Step | Exercise | Expected evidence |
| --- | --- | --- |
| T01 | Run [locked migration verification](../../tools/locked-migrate/verify.py) with [store delivery sources fixture](../../backend/database/tests/store_delivery_sources.sql). | Existing rows default to both sources enabled, disabling both fails (`-3`), new orders for a disabled source fail (`-1`) with zero stock mutation, and committed orders still replay. |
| T02 | Regenerate sqlc and OpenAPI consumers; run Go tests for `merchants`, `commerce`, and `fulfillment` plus [client tests](../../packages/api-client/src/product-client.test.cjs). | Legacy omission, opt-in projection, validation errors, and malformed responses are covered. |
| T03 | Qualify Chrome E2E at the coherent acceptance checkpoint using `verify_dev.py --runtime-only` with Merchant disabling `store` delivery, Customer seeing only `bthwani`, raw API `'store'` order returning 409, and Merchant re-enabling. | The affected delivery journey passes with zero page errors at mobile and desktop viewports. Reuse valid evidence during edits; run the full harness at applicable acceptance. |

Exercise a temporary service-area directory failure in the existing Merchant sources Chrome scenario: previously assigned zones cannot be removed or overwritten, a separate service-method edit still persists, and targeted retry renders the unchanged assigned zone selected. Confirm Customer reflects each source toggle.

While the Customer has an address and an explicitly selected Store Captain, disable that source in Merchant settings and refresh the Store. Verify the address stays, confirmation is blocked, and explicitly choosing BTHWANI Captain restores confirmation.
