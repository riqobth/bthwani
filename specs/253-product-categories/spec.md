# Managed product categories

## Problem and goals

Catalogue imports can suggest names but have no authoritative product category.
Store activity, product category and merchandising sections have different
owners. Operators need to maintain product categories and assign them to
shared products. Merchants need read-only category suggestions during import.

## Proposed architecture

Catalog owns a flat list of categories with Arabic and optional English names,
search aliases, active state and revision. Categories have stable IDs. Operators
create, edit and retire them. Retirement preserves existing assignments and
removes the category from new choices and suggestions. Names and aliases are
bounded and validated. No category is created by an import.

A shared product has at most one optional category. Assignment requires an
active Operator, the product revision and an active category. The transaction
locks the product and category, updates the product revision and records an
event. Private Store products remain scoped to their Store. Product category
suggestions use the active category names and aliases, and never commit a
classification. Existing reviewed offers retain their identities and stock.

Operator manages categories and assigns a category in the shared catalogue
editor. Merchant reads the active categories through a Store-authorized endpoint
and sees matching suggestions alongside name suggestions. Categories are
informational in the import. Product classification requires Operator action.
Customer category discovery is coordinated with issue 58 and remains a
separate acceptance outcome.

## Alternatives

Fleetbase Pallet Product.php at 4b2cb8c38454ea156955d5088e1aa4f93500e744
references a category ID. Its heading import does not manage categories.
Fleetbase Storefront at 6d9ab8f91d26e007c7773f99b560737dd6a476f3
uses `addon/components/storefront/product/category-sidebar.js` for a nested
management view and inventory groups. BTHWANI keeps product classification
separate from Store inventory and merchandising. No source is imported.
Shopify product-taxonomy at df4a7412c3da6225b4f55689f99af388df5dab1c
provides a large hierarchical taxonomy under MIT, including English data.
Its current source is an unstable release without Arabic distribution.
Importing the entire taxonomy would introduce translation and update
obligations before local categories have been curated. Keep stable BTHWANI
identities and evaluate mappings to the external taxonomy later.
A free-text category per offer would duplicate identities and conflate
Store offers with product classification. A flat managed list is sufficient
for this increment and can be extended with hierarchy when required.

## Risks and limits

Only active Operators may mutate global categories or shared products.
Store reads require current Store access. No cross-Store private product
data is returned. Use optimistic revisions and durable readback. Bound list
sizes and alias lengths. Concurrent retirement and assignment must serialize.
Retired categories remain visible on existing products with their state.
Suggestions are deterministic and require human review. No paid services,
automatic classification, images or public category navigation in this slice.

## Identity, limits and recovery

Normalize search keys with lower case, collapsed whitespace, Arabic alef
variants, Arabic diacritics and tatweel removal. Preserve display names.
Each category has an Arabic name of 1–120 characters, optional English name
of up to 120, and up to eight aliases of 3–80 characters. Normalized terms
are unique across all categories, including retired ones. Duplicate terms
within one category are rejected. Category edits replace their terms in one
transaction. Serialize category writes and enforce uniqueness in the database.
List pages contain at most 100 entries. Suggestion requests contain at most
100 titles of up to 120 characters and return up to three active categories
per title, ranked by the longest matching term and then stable ID.

Category assignment changes the shared product revision and records the
previous and new category in the catalogue event stream. It also increments
linked store item revisions in the same transaction, matching shared product
updates. It preserves product, variant, offer and stock identities. Lock the
category before the product for assignment and retirement. A stale revision
returns conflict. Concurrent retirement cannot assign an inactive category.

Category creation uses a client request UUID and an immutable creation
receipt. Replaying the same request returns the receipt and conflicting input
returns conflict. Edits and assignments use expected revisions. On an unknown
outcome, reload the category or product and compare the intended state before
retrying. Operators can safely retry a create with the original UUID.

## Scope and matching

Only global products with scope_store_id IS NULL can receive a category.
Check scope under the product lock. Private products cannot be classified by
this operation. Promotion starts uncategorized. A null category explicitly
clears an assignment, including a retired category, at the expected product
revision. An unchanged assignment returns the current revision without a write.

Retired categories remain editable and visible in Operator's paginated list.
Activation requires an explicit revisioned edit. Search titles use the same
normalization as terms. Match complete space-delimited phrases after replacing
punctuation with spaces. Terms shorter than three characters do not suggest.
No match returns an empty list. A failed batch leaves manual matching usable.
Suggestions are read-only and never enter the import command.
