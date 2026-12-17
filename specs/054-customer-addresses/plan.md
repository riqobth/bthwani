# Customer saved delivery addresses

Graphify impact analysis across `geography`, `identity`, `api-client`, and `customer` (543 nodes, 1564 edges) traced `Geography`, `New()`, `CustomerHome.tsx`, `Market.tsx`, and `StoreExperience.tsx` (`CartReview`) as the direct owners and consumers for saved address management and one-tap checkout fill.

1. Apply [migration 00065](../../backend/database/migrations/00065_customer_addresses.sql) to add `geography.customer_addresses`, `geography.customer_saved_addresses`, and `SECURITY DEFINER` CRUD functions (`create_customer_address`, `update_customer_address`, `delete_customer_address`) granted to `scope_runtime`.
2. Add `GET /me/addresses`, `POST /me/addresses`, `PUT /me/addresses/{id}`, and `DELETE /me/addresses/{id}` to [OpenAPI](../../backend/contracts/http/openapi.json), regenerate sqlc, Go HTTP types, and `@bthwani/api-client`, and implement [addresses.go](../../backend/internal/modules/geography/addresses.go).
3. Build `AddressesPanel` in `apps/customer/src/features/addresses/` using `@bthwani/ui-expo/components` and `@bthwani/design-tokens` (Arabic/RTL-first, accessible, responsive at 390px and desktop), and wire one-tap selection into [CustomerHome](../../apps/customer/src/features/home/CustomerHome.tsx), [Market](../../apps/customer/src/features/discovery/Market.tsx), and [StoreExperience](../../apps/customer/src/features/discovery/StoreExperience.tsx).

4. Treat the street as scoped to the selected area while composing a destination. Clear it when changing to a different known area, not on initial selection or reselecting the same area. Selecting a saved address replaces the area, street and recipient together. Keep existing Geography and Commerce contracts unchanged.
