# Analysis

The checkout already reuses the Customer address book. Transport forms previously required repeated street entry. The Fleetbase Storefront upstream revision 1b6c0b07a850e8253ec6609632b9af8165a0c3f5 has separate checkout pickup waypoint behavior, which does not own personal address selection. Reuse BTHWANI's authorized address contract and existing form controls. No external code or assets were imported.

Selection is explicit and remains editable. Only currently active service areas are offered. The recipient is filled only for an explicit parcel destination selection. Address-book failure does not block manual entry.

## Verification

- Focused HTTP and Chrome passed 63 checks with synthetic accounts, including keyboard selection, duplicate labels, editable endpoints and parcel recipient selection.
- Customer Web export, check:live and check:fast passed. The narrow-screen Chrome capture is in [customer-ride-mobile.png](customer-ride-mobile.png).
- The source-first Customer preview is running. Native device behavior remains unqualified.
