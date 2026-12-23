
## Editable budget proposal

Use the existing Store budget preview for current prices. Calculate suggested
quantities with exact integer arithmetic, preserving the displayed cart order.
Validate edits against the reviewed quantities and budget. Apply the resulting
cart in one owner-scoped update. Preserve the prior cart if its checkpoint
cannot be saved or cleared. Reuse the existing Arabic form controls, semantic
colors and feedback. The proposal performs no purchase or reservation.

The UI review used the existing BTHWANI design system and brand, UI/UX Pro Max
form feedback guidance and Impeccable task-focused interaction guidance.
The Expo controls remain the shared application components.

## Marketplace barcode discovery

Reuse the Catalog public GTIN projection and Merchants publication consent
view. Return up to 24 offers ordered by global offer ID with a cursor. Keep
barcode assignments private. Normalize input digits in the shared client,
validate checksums, and retain the search when opening a Store. Reuse the
existing Store search and BTHWANI form controls. Fleetbase Storefront network
membership separation is recorded in spec 278, and the Store GTIN behavior in
spec 172. No upstream code is imported.

## Merchant current order counts

The previous overview and navigation counted the currently loaded order page,
which can be filtered, searched or incomplete. Commerce now counts the scoped
Store order projection across all pages, using the Merchant ownership view in
the same read. The Merchant workspace shares this result between navigation
and overview and refreshes after order changes and foreground recovery.
No historical reporting period is used for current work.
