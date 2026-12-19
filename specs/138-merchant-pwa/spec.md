# Merchant PWA

The existing Merchant Expo web export is installable from supported browsers.
It provides an installation control and iOS guidance, and displays a public
offline page when navigation fails. Store, catalogue, stock and order data
remain server-authorized and are never cached by the service worker.

Customer and Merchant share the Expo installation control and registration.
Each export has its own manifest, icons and worker. Chrome export checks cover
installability, the install control, cache isolation, offline navigation and
online recovery. Device installation on Android and iOS remains unverified.
