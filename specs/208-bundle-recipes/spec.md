# Store bundle recipes

[Inventory issue 24](https://github.com/riqobth/bthwani/issues/24) and [owner decision 37](../../docs/BTHWANI-PRODUCT-AUDIT.ar.md).

A Store owner can save a named draft recipe containing existing available offers and the quantity of each required for one bundle. The recipe is owned by the Store, uses the same component limits as availability preview, and can be read back after a lost response. A draft has no independent stock, price, publication or customer purchase path.

The owner can distinguish an existing saved recipe from an unsaved selection. A repeated request with the same identifier and content returns the original result. Reusing the identifier with different content is rejected. Foreign Stores and revoked owners cannot read or create recipes. Saving must not change stock, reservations or financial records.

Bundle publication, pricing, assembly and checkout are separate outcomes requiring their own verified contracts.
