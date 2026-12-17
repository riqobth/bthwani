# Private branch directory

Add one Store-owned table with a scoped UUID, area FK and revision; no backfill. Reuse the existing identity and grant authority and the current Geography activity. Keep the active flag separate from the derived area status. Serialize directory writes by the Store owner row to bound the directory at 30 and protect duplicate-site decisions. No field is an availability override.

Use the Merchant Store workspace and existing Arabic design-system controls. Use OpenAPI and generated clients with a single catalogued endpoint for the list and a stable UUID for creates and edits. Prices, payments, location-based inventory allocation, public pickup locations and fulfillment selection are separate admissions; do not start routing committed orders through the new directory.
