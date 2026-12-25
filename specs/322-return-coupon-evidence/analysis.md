# Consistency and risk analysis

The original read represented a gross line and a net order without the
coupon explaining the difference. The client correctly rejected that
relationship under the old contract. The read projection now exposes the
captured coupon and all exact lines after Finance validates them.

A client-only relaxation would accept conflicting totals. A new allocation
rule would invent commercial terms. The current implementation preserves the
original net and allows only the already supported single-line full refund.
A rounded-zero coupon still requires explicit review and cannot enter the
partial-refund path.

An old client can read the legacy payment projection, but its old attestation
write cannot record a coupon. The new writer checks the current snapshot and
explicit acknowledgement under the order lock. Existing recorded refund
receipts retain exact replay. Unrecorded coupon evidence needs fresh review
after migration. A changed captured term or any line changes the version.

Invalid historical coupon data fails the evidence page closed with 503.
Per-row recovery would require an explicit conflict projection and disabled
actions for that row. No invalid coupon is presented as a valid payment.

Deploy the migration and backend before the updated client. A new client
rejects an old server's response when the negotiated projection marker is
absent. Rolling back the client leaves non-coupon behavior available and
coupon attestation blocked until a compatible client is restored. No
historical journal or receipt is rewritten.
