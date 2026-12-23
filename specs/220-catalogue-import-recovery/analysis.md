# Analysis

Reconciliation note: historical spec `076-catalog-batch-import` covered Merchant-side CSV import, which was intentionally retired when `0577acb` centralized catalogue identity management in Operator (`apps/operator/src/features/catalog/CatalogueImport.tsx`).

Two concrete defects remained in the active Operator importer:
1. Blank lines (common in Excel/Sheets CRLF exports) caused the entire CSV preview to fail, and `rows.length > 101` counted blank lines toward the 100-row cap.
2. Any failure during sequential import showed a generic message without marking which row stopped.

No backend or OpenAPI changes are needed. Existing retry semantics skip rows already marked `'أُضيف'`.
