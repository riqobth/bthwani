# Store delivery source configuration

[Store operations #54](https://github.com/riqobth/bthwani/issues/54) · [Fulfillment #55](https://github.com/riqobth/bthwani/issues/55) · [Plan](plan.md) · [Verification tasks](tasks.md)

## User scenarios

1. A Merchant configures delivery in Store availability and enables or disables **Store Captains** (`storeDeliveryEnabled`) and **BTHWANI Captains** (`platformDeliveryEnabled`) independently. When delivery is enabled, at least one delivery source must remain active.
2. A Customer browsing a Store or reviewing a saved checkout attempt sees only the delivery sources the Store currently allows. If only one delivery source is enabled, checkout selects it automatically.
3. If a Store disables a delivery source after a Customer saved a checkout draft, the Customer sees an alert and cannot submit with the disabled source, while any already-committed order using that source still replays idempotently and completes.

## Acceptance

- `merchants.store_availability` enforces `NOT delivery_enabled OR store_delivery_enabled OR platform_delivery_enabled`.
- `commerce.create_order_with_delivery_source` rejects new delivery orders for a disabled source with a conflict (`-1`) before creating an order or reserving stock, while honoring retries of already-committed orders.
- Older API clients continue to receive the exact legacy field count unless `includeDeliverySources=true` is requested.
- If the service-area directory is unavailable, the Merchant can see persisted coverage but cannot remove, add, or save zones until a fresh read succeeds. Independent service-method changes retain the existing zones. A successful empty response remains distinct from an outage.

- If a Store refresh disables the delivery source the Customer explicitly selected, keep the eligible address and require a new source selection or pickup. Do not silently substitute another Captain pool. A single source can still be selected by default before the Customer chooses one.
