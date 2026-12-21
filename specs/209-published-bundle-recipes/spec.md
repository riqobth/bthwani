# Publish and buy Store bundle recipes

[Issue 24](https://github.com/riqobth/bthwani/issues/24) and [owner decision 37](../../docs/BTHWANI-PRODUCT-AUDIT.ar.md).

A Store owner can explicitly publish or withdraw a saved recipe. Publication has no independent stock or price. Customers see the component quantities and current individual offer prices in the Store and can add one bundle's components to the cart together. Checkout reviews and reserves the actual component offers through the existing order path. The displayed sum uses existing offer prices without a new discount.

Public discovery exposes only published recipes of a published Store with available, same-currency components and positive saleable central capacity. The current estimate does not guarantee stock. Checkout revalidates current prices and aggregates physical stock demand, including shared stock and existing cart lines.

Publication commands require owner authorization, an expected revision and a request identifier. Exact retries recover the original acknowledgement. Changed retries and stale revisions conflict. Withdrawing hides the recipe from future public reads and does not alter existing carts or orders.
