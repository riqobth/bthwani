# Purchase order receiving plan

Inventory owns purchase records and links them to existing stock receipts. A row lock serializes receipts against the ordered quantity. The stock unit is captured at creation and checked before new receipts. Catalogue handlers expose scoped operations. The Merchant stock detail provides the central receipt journey and durable retry storage.

The initial UI supports central receiving. The API also accepts a branch under the existing branch authorization and availability checks. No supplier payment or accounting entry is implied.
