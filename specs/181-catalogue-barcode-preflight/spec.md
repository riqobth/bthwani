# Catalogue barcode preflight

Issue [#24](https://github.com/riqobth/bthwani/issues/24)

Merchant CSV documents may include an optional final gtin column. The Merchant explicitly checks normalized GTINs against the authorized Store before preparing a new offer. Existing matches can be inspected. Failed lookups remain unresolved and cannot be treated as unused codes.

An unused code can be carried into the single-offer form. After confirmed creation, the existing barcode editor opens with the proposed code for explicit review and saving. Batch creation excludes coded rows. Creation and barcode assignment remain separate operations, so a code can become occupied before saving. The editor enforces the existing conflict and recovery behavior.
