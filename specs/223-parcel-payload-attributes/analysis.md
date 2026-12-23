# Analysis 223 — Consistency & Risk

- **No pricing invention**: Attributes inform vehicle fit and careful handling only. Operator quoting remains independent.
- **Offer privacy**: Unassigned offers expose only `itemType`, `sizeClass`, `weightGrams`, `fragile` alongside existing area names and quote terms. `recipientName`, `pickupAddress`, `dropoffAddress`, `parcelDescription`, and `operatorNote` remain hidden until acceptance.
- **Exact numeric storage**: `weight_grams` is stored as PostgreSQL `integer` (`1..500000`). UI accepts decimal kilograms and converts via `Math.round(kg * 1000)` after strict numeric validation.
- **Idempotency**: Changing any payload attribute while reusing `requestId` triggers `23505` / HTTP `409`.
- **Backward compatibility**: The 8-arg `create_parcel_request` SQL overload delegates to the 12-arg function; all new OpenAPI fields are optional.
