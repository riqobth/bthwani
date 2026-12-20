# Catalogue import matching

Issue [#24](https://github.com/riqobth/bthwani/issues/24)

Before creating offers from CSV, compare selected rows with authorized Store offers and other selected rows by normalized title and unit. Show possible matches and require explicit review before creating a separate offer. Changes to the selected matching rows invalidate the prior review.

Matching is advisory. Titles and units do not establish SKU identity. This increment does not update existing offers or match by GTIN.
