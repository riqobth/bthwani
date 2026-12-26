# Customer order history search

## Outcome

Customers can find their own orders across the selected history state by
order number, Store number or words in purchased item names. Search applies
before pagination and preserves the existing order detail and recovery flows.

## Acceptance

- Search only the authenticated Customer's order snapshots.
- Match Arabic letter forms, diacritics and Arabic or Persian digits.
  Each word may match a different item in the same order.
- Keep newest-first results and an exclusive cursor within the search.
- Reject invalid or duplicate search parameters and preserve unfiltered reads.
- Reset pagination on search changes, suppress stale responses and retain
  explicit unavailable and retry states.
- Verify matching beyond the first page, ownership, pagination and the
  rendered Customer journey.
- Open the signed-in order history independently of wallet, address and
  checkout recovery reads. Verify scope before showing orders. A subsequent
  checkout still requires its own verified recovery reads.
