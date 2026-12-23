# Merchant CSV offer import

Read a bounded CSV file, recognize offer columns and allow the Merchant to map
columns. Match published catalogue variants by exact GTIN or explicit search
selection. Show invalid rows, duplicates and existing offers before approval.
Create selected new offers in order using the existing catalogue command.
Persist reviewed commands and their progress in the authorized account and Store
scope. Stop on rejection or unknown outcome and replay unknown commands with the
same request identity. Existing offers are reviewed through the existing editor.

CSV is limited to 100 rows and 64 KiB. Preserve GTIN leading zeros. Do not infer
identity from a title. No atomic batch is promised. Excel workbooks and bulk
updates remain separate acceptance work under issue 24.

Fleetbase Pallet 4b2cb8c38454ea156955d5088e1aa4f93500e744,
server/src/Imports/ProductsImport.php uses heading rows but supplies no import
implementation. Adapt heading recognition to BTHWANI's existing shared catalogue
and offer receipt owners. No source imported.
