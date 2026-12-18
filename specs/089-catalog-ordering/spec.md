# Merchant catalogue ordering

## User stories and acceptance

### P1 — Find low-stock offers

A Merchant orders the loaded Store catalogue by available quantity to identify offers needing attention.

1. Given offers with different quantities, when the Merchant selects ascending quantity, then the lowest quantity appears first.
2. Given equal quantities, the order is stable by offer ID.
3. Given a search, when ordering changes, then the search remains applied and the page returns to the beginning.

### P2 — Find offers by name

A Merchant selects name ordering to scan the catalogue in Arabic.

1. Given Arabic offer names, when name ordering is selected, then the names follow Arabic collation with numeric ordering.
2. Given an open offer editor, ordering cannot change until the editor closes.

### P3 — Open stock from a barcode

A Merchant searches a barcode while using a custom order.

1. Given a matching offer outside the current search or page, when the Merchant opens its stock, then the search clears and the offer appears on its page in the selected order.

## Requirements

- Preserve the original loaded order as a selectable option.
- Sort a copy of the authorized loaded offers without changing their data.
- Keep search, pagination, editor locking and barcode navigation consistent with the selected order.
- No server contract, authorization or mutation changes are required.

## Success criteria

The selected order is visible to assistive technology and the displayed offer sequence matches it. Search and barcode navigation reach the intended offer without losing an open editor.
