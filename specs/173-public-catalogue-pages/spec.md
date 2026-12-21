# Public Store catalogue pages

Issue [#24](https://github.com/riqobth/bthwani/issues/24)

The Customer Store opens with up to 24 eligible offers. Subsequent pages use the last offer ID as a cursor. Search remains independent of the loaded pages. The Customer can review offers added from search or later pages.

## Acceptance

- Return published, available offers with eligible central or pickup stock in ascending ID order, without duplicate IDs across pages.
- Preserve the existing unpaged API for existing consumers. Reject paging combined with search or without pickup stock.
- Keep cart review and checkout validation tied to current offer terms. Restore a cart containing later-page offers by obtaining a full current catalogue when needed.
- Name and price ordering obtain the full catalogue before sorting. Retry failed reads without discarding the cart.
