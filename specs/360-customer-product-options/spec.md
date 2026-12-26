# Customer product options

A Customer inspecting a Store offer can see and add the other published,
saleable variants of the same shared catalogue product in that Store.

## Acceptance

- Use the catalogue's explicit shared product identity. Never group by title,
  barcode similarity, or Store-private names. A private offer remains a
  single offer until an authorized catalogue link exists.
- Each option shows its own title, unit, currency, price and available stock.
  Adding an option preserves its own offer identity and existing cart checks.
- A Store card offers “عرض الخيارات” when another saleable option exists.
  A single offer keeps the direct add action.
- Exclude other Stores, unpublished, unavailable, exhausted and measured offers
  from this discrete-offer list. An unavailable anchor returns a recoverable
  error. Bound and paginate results in stable offer-ID order.
- Include the selected offer on the first page even when its ID is outside
  the first group of siblings.
- Loading, failure, retry and closing retain the existing cart. Store preview
  remains synthetic and makes no external requests.
