# Operator PWA

The Operator Vite export provides its own manifest, icons, installation
control and public offline page. The service worker caches only that page.
Administrative data and API responses remain server-authorized and uncached
by the worker. Service worker registration is disabled in Vite development.

Chrome checks cover the export's installability, offline navigation, recovery
and cache isolation. A synthetic authenticated preview checks the installation
control. Physical Android and iOS installation remains unverified.
