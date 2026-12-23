# Store marketplace visibility

A Store has one canonical link, catalogue, stock, prices, orders and payment
flow. The Merchant controls one option, “إظهار متجري في سوق بثواني”.
A published Store appears in marketplace discovery only when enabled.
Disabling it preserves direct access and all existing obligations.

Merchants owns publication and the visibility option. Operators approve
publication through the existing review. There is no separate direct-only
publication or Operator visibility decision. A scoped owner can change the
option before or after publication. Revision checks protect concurrent writes
and allow recovery after a lost response.

Historical consent is unknown. Preserve prior Operator decisions for history
and direct publication, and require the Merchant's explicit choice for market
discovery. Direct pickup and catalogue reads use direct publication.
Rollback refuses to discard consent or broaden visibility for populated
published data and requires a reviewed recovery migration in that case.

Fleetbase Storefront revision 6d9ab8f91d26e007c7773f99b560737dd6a476f3
uses network invitations and membership in
`server/src/Http/Controllers/NetworkController.php`. BTHWANI needs one
visibility option for its single market. The implementation uses the existing
Store authority without importing AGPL code or introducing network identities.
