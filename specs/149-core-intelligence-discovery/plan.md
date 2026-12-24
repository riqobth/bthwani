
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

## Complete basket comparison

Reuse the marketplace consent view, private effective GTIN mapping and public
catalogue projection. Return only complete, unambiguous matches in bounded
pages. Compare discrete sale units in one currency using exact minor units.
Keep checkout and cart writes outside the preview. The existing Fleetbase
Storefront comparison in the barcode section informs the network boundary.
The same-context review excludes ambiguous identities and measured packs.
Fresh-context EGM review is unavailable under the host delegation restriction.

## Merchant current order counts

The previous overview and navigation counted the currently loaded order page,
which can be filtered, searched or incomplete. Commerce now counts the scoped
Store order projection across all pages, using the Merchant ownership view in
the same read. The Merchant workspace shares this result between navigation
and overview and refreshes after order changes and foreground recovery.
No historical reporting period is used for current work.

The public Store name is returned with each match so the Customer can identify
and open it. The source and target catalogue projections share one database
snapshot. Quantity and amount validation remain in the catalogue HTTP owner.
Local review and seeded invariant checks cover the matching boundary.
CodeRabbit source transfer lacks explicit authorization. Fresh-context EGM
review remains unavailable under the host delegation restriction.

## Marketplace Store search relevance

Rank the existing authorized public Store results locally before pagination.
Reuse the shared Arabic search normalization and preserve explicit user sorting.

## Merchant stock attention

Reuse the existing owner-provided `stockAttention` field. Filter the loaded
authorized catalogue by the selected signal, keeping editing and stock
commands in the existing catalogue workspace. No stock threshold or write
rule is added to the application.

## Operator settlement attention

Reuse the authorized Finance unsettled-order projection. Sort missing terms
first with order ID as the tie breaker, and provide a reversible local filter.
Keep all settlement writes and receipt recovery at the existing Finance owner.

## Stock-review handoff freshness

Read the existing owner-provided catalogue on overview entry and explicit
refresh. Keep its count snapshot independent of the editing workspace. Before
opening the filtered catalogue or an item's stock, refresh the workspace's
catalogue and respect intervening navigation.
