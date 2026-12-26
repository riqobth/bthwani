# Customer order handover filters

## Outcome

Customers can filter their own order history by delivery or pickup, as observed
in the Tawseel One order history. The filter combines with order state and
search, and applies before pagination.

## Acceptance

- All handover methods remain the default, including older orders without a
  recorded method. Delivery and pickup show only orders with that method.
- Search, order state, exclusive cursors and authenticated ownership apply
  together. Invalid or duplicate methods are rejected.
- Changing the method resets pagination and prevents stale results from
  replacing the current selection.
- Verify the HTTP contract, owned data, pagination, search and the rendered
  Customer journey with fictional local fixtures.
