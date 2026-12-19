# Catalogue import rejected row

## Outcome
A Merchant can explicitly skip a definitively rejected row and continue the reviewed batch without recreating confirmed offers.

## Acceptance
- Preserve the processed prefix and skipped indices across reload in the existing scoped batch slot.
- Permit skipping only immediately after a definitive rejection. Unknown outcomes must replay the original identity.
- Show confirmed and skipped rows separately. Resume remaining commands in order.
- Keep existing saved batches readable.
