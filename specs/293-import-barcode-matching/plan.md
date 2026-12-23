# Plan

Reuse the existing scoped catalogue lookup and the four-worker limit used by
name suggestions. Keep barcode matching exact and preserve review.

The catalogue comparison in #24 covers Storefront models at 1b6c0b0 and
Pallet models at d1b07c8. Retain BTHWANI's catalogue and offer authorities.
The import needs bounded client reads and partial recovery, with no reference
code imported and no change to stock or offer writes.
