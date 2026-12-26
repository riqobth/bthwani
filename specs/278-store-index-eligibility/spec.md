# Store index eligibility

A published Store has one canonical Customer route. Marketplace discovery
and external search indexing are independent publication preferences. A
Merchant may enable either preference without enabling the other. Search
indexing starts disabled for existing and new Stores. Drafts never expose a
public page, even when search is enabled.

Merchants owns the indexing preference and determines eligibility from the
published Store and the current search setting. Revocation immediately
returns noindex metadata. Failed reads never grant indexing. The Customer Web
route supplies initial HTML and updates the same metadata during navigation.
The metadata title, description, path, robots and site name come from the
same Merchants projection in both responses.

Fleetbase Storefront separates network membership from Store access
(6d9ab8f91d26e007c7773f99b560737dd6a476f3, NetworkController.php).
BTHWANI uses its own publication and permission rules without importing code.
