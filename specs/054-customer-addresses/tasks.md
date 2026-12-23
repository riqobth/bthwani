# Verification tasks

| Step | Exercise | Expected evidence |
| --- | --- | --- |
| T01 | Run [locked migration verification](../../tools/locked-migrate/verify.py) with [customer addresses fixture](../../backend/database/tests/customer_addresses.sql). | CRUD, single-default uniqueness, cross-person `0` isolation, `-1` revision conflict, max-20 `-5` limit, inactive area visibility/rejection, and `scope_runtime` least privilege pass. |
| T02 | Regenerate sqlc and OpenAPI consumers; run Go tests for `geography` and `commerce` plus [client tests](../../packages/api-client/src/product-client.test.cjs). | Strict request/response validation and error mapping are covered. |
| T03 | Qualify Chrome E2E at the coherent acceptance checkpoint with `verify_dev.py --runtime-only`: create two addresses, set default, switch Customer accounts, select saved address at checkout, place order, delete address. | Zero cross-account leakage, committed order retains destination snapshot, and zero page errors at 390px and desktop widths. |
| T04 | In the focused Chrome address journey, interrupt the address list and public service-area reads separately after saving two addresses, then refresh after each recovers. | The panel does not report a false zero. It preserves the list during the service-area outage, blocks creation until both inputs are known, and restores controls after recovery. |
| T05 | In Chrome, provision two real active areas, select a saved address, reselect its area, and switch to the other in both editing and checkout. | Same-area clicks preserve the street; switching area clears it and disables save/checkout. Reapplying a saved address restores a valid complete destination, and the committed snapshot remains unchanged after deletion. |

In Chrome, refresh the same Store while reviewing a delivery address, then remove its selected area through the authorized Merchant settings. Verify the former address cannot be submitted in the remaining area, then restore coverage and confirm only after explicitly choosing the eligible address again.

## Device location suggestion

When a Customer explicitly requests a native location suggestion, compare the
geocoder's known city with the selected service area's city. Show a warning and
an explicit confirmation when they differ. Manual entry remains available.
Missing city names and differing local spellings cannot establish geographic
membership. No location is requested on opening the form.

Focused city comparison tests, live and fast checks passed. The Customer
Android export passed in 32.5 seconds. A physical Android device was connected,
but the local preview profile was stopped with schema activation pending.
The device diagnostic found no recent Customer missing-module errors and
reported Captain stopped. Actual permission, geocoding and warning interaction
remain unverified on a device. iOS runtime acceptance remains open.
