# Customer Store product search

The Customer can open product search from the Store header, find a published
offer, and open its details or options without scrolling through the Store.

## Acceptance

- Open a focused search field from the Store header on narrow and wide screens.
- Reuse the Store-scoped search, including its validation, debounce and retry.
- Show loading, empty and failed states, and allow clearing the query.
- Select a result to open its existing details or linked options. Preserve the
  query and cart when closing. Return from details to the same search. Escape
  and the visible close action dismiss it.
- Show results in groups of 24 and allow loading the remaining results.
- Keep the existing inline search usable and use the same query for both views.
- The Merchant preview remains read-only and does not expose Customer actions.

## Product images in search results

Show the published catalogue thumbnail alongside each result, using the
existing package placeholder when an image is missing or unavailable. Image
requests must respect the catalogue endpoint's 24-identifier limit. Loading
images must leave search, selection and cart actions available.
