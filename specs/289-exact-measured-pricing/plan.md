# Plan

Use one exact measured-price calculation at the Catalogue write boundary and one matching client calculation for Merchant previews and input validation. Preserve the existing fixed-pack creator, authorization and replay behavior. Verify zero, fractional minor amounts, invalid inputs and overflow.

Fleetbase Pallet revision 732eeedbea1675ea2252a92154c675ace1bc9c73 was inspected in server/src/Models/ProductVariant.php, server/src/Support/ProductVariants.php and server/src/Http/Requests/CreateProductVariantRequest.php. Its weight fields and variant sheet do not establish a variable-sale price or fulfillment contract. BTHWANI keeps typed sale measurement and its own exact pricing. No upstream code was imported.
