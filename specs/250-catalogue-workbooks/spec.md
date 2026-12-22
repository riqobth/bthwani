# Catalogue workbook preview

Store owners can select an XLSX workbook and preview a visible worksheet.
For multiple visible sheets, require a choice. Feed the selected rows into the
existing column mapping, matching, review and durable import job. Preview has
no write effect. Reject unsupported or oversized files, formulas, external
relationships, macros and excessive coordinates without silently truncating.
Use raw cell values to avoid silently rounding numeric prices. Advise storing barcodes as text.

Fleetbase Pallet revision 4b2cb8c38454ea156955d5088e1aa4f93500e744
server/src/Imports/ProductsImport.php supports heading rows. BTHWANI uses its
own reviewed job and adds a bounded, authorized workbook preview. Excelize
v2.11.1 is evaluated for XLSX parsing and raw values.
