# Full synthetic credit refund with a merchant coupon

## Outcome

[Finance #23](https://github.com/riqobth/bthwani/issues/23) owns the reversal.
[Store Orders #52](https://github.com/riqobth/bthwani/issues/52) owns the
inspection. An authorized Finance operator can refund a fully returned,
single-line order paid and settled in internal credit with a merchant-funded
coupon. The Customer and Merchant can read the
linked receipt within their existing order access.

## Boundaries

The approved refund scope in [240](../240-inspected-credit-refund/spec.md)
requires original payment, settlement, captured terms, an apparently intact
full inspection and current attestation. The coupon capture is owned by
Promotions under [145](../145-order-coupon-redemption/spec.md). The refund
uses the original net payment and exact settled Merchant and platform shares.
Later coupon expiry or deactivation does not change the purchase.

This increment accepts a positive paid amount with a single order line and a
captured, unreleased Merchant-funded coupon, including a discount that rounds
to zero. It retains the separate refund
approver grant and rejects self approval. It does not restore coupon usage,
allocate discounts across lines or partial quantities, authorize external
payment, or approve commercial terms. Zero-paid orders have no credit to
refund. Mixed tender, cash, external providers and missing or conflicting
historical evidence remain ineligible.

## Acceptance

- Verify coupon ID, Store, code, currency, funding, original arithmetic and
  release state against the order and exact line.
- Verify the original hold and settlement entries and every posting,
  including the Store's Merchant beneficiary. Reverse the original net and
  shares in a balanced linked journal entry.
- Bind the reviewed evidence to the captured coupon and exact line. Deny
  changed evidence and reuse of a request for another operation. Preserve
  existing no-coupon evidence versions and recorded receipts.
- Serialize duplicate requests and recheck funds after competing payouts.
  Revoked authority cannot write or replay a receipt.
- Verify Operator confirmation, lost-response recovery and scoped Customer
  and Merchant readback through real HTTP and browsers.
