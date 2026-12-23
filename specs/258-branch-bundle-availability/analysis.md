# Acceptance review

Inventory remains the owner of the preview. The location query groups demand
by physical stock and uses the existing saleable-lot calculation. An absent
branch balance contributes zero; the central entry point delegates to the same
query. The preview never writes or reserves stock. Assembly rechecks at commit.

The Merchant review loads the estimate for its selected location, discards
stale replies and offers retry. The browser journey checks central and branch
estimates, a failed read and retry, and assembly recovery after a lost reply.
The separate Postman run passed 6 requests and 24 assertions against the real
HTTP service. The focused HTTP/Chrome journey passed 17 checks. The 100x
sampled validation check caught 8 of 8 planted edits with seed 1. Go tests,
Merchant typecheck and Web export, and live and fast checks passed.

The isolated SQL fixture checks shared stock, missing balances, expired lots,
foreign and disabled branches, authorization and unchanged movements. The
full locked migration verifier passed 525 checks in approximately 362 seconds,
including lock contention and interruption recovery. The
existing Fleetbase Pallet `d1b07c89564fca3616e258a9166c5d008cf1a851`
`server/src/Models/StockTransfer.php` comparison informs location ownership;
no upstream code was imported. Native device acceptance remains unverified.
CodeRabbit was not used because external source disclosure was not authorized.
Native navigation explained the relevant ownership, so Graphify was unnecessary.
