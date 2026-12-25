Reuse the bounded CSV/workbook parser, existing durable Catalogue job,
`catalog.create_measured_shared_offer` and Inventory's fixed-pack identity.
Extend the optional input and review only for explicit measurements. Keep
ordinary imports and their historical commands unchanged.

Fleetbase Pallet `4b2cb8c38454ea156955d5088e1aa4f93500e744`,
`server/src/Imports/ProductsImport.php`, supplies heading recognition.
The existing BTHWANI job already provides scoped, durable execution and
recovery. Adapt the heading workflow and retain the existing typed pack owner;
no upstream code is imported. The alternative of interpreting unit labels
would change legacy stock semantics, so reject it. Variable fulfillment
requires separate stock, consent and financial authorities.
