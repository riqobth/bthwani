# Spec 223 — Parcel Payload Attributes

## Context & Reference Decision
Owning issue: **#57** (`Deliver independent courier and logistics service journeys`).
Reference comparison: Fleetbase Fleet-Ops `Payload` model carries structured package attributes (type, weight, size/dimensions, handling flags) rather than relying solely on free-text descriptions. BTHWANI adapts this concept to its PostgreSQL-owned `logistics.parcel_requests` table using integer grams (`weight_grams`) to avoid floating-point drift, keeping all fields optional and strictly separating eligibility/handling metadata from pricing rules (no commercial tariff is invented).

## Requirements
1. Optional structured attributes on parcel creation and readback:
   - `itemType`: `documents` | `food` | `electronics` | `clothing` | `other` (nullable)
   - `sizeClass`: `small` | `medium` | `large` | `oversized` (nullable)
   - `weightGrams`: integer `1..500000` (nullable; 500 kg max)
   - `fragile`: boolean (default `false`)
2. Idempotent request intent check:
   - Replaying the same `requestId` with different payload attributes MUST fail with `23505` / HTTP `409`.
3. Offer privacy boundary:
   - Unassigned Captain offers (`captain_list_parcels` when unassigned) expose `itemType`, `sizeClass`, `weightGrams`, and `fragile` so Captains can judge vehicle fit before accepting, while continuing to exclude `recipientName`, `pickupAddress`, `dropoffAddress`, `parcelDescription`, and `operatorNote`.
4. Backward compatibility:
   - Existing 8-argument `logistics.create_parcel_request(...)` SQL callers and OpenAPI clients omitting these fields continue to work seamlessly.
5. UI across all three roles:
   - Customer (`ParcelsPanel.tsx`): optional Arabic selectors for `نوع الشحنة`, `الحجم`, `الوزن (كجم)`, and `قابل للكسر` toggle; displayed as concise badges on parcel cards.
   - Captain (`CaptainParcelsPanel.tsx`): shows payload badges on both unassigned offers and assigned parcels.
   - Operator (`LogisticsPanel.tsx`): shows payload badges in the `الوصف والمستلم` column.
