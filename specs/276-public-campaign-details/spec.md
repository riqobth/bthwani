# Public campaign discovery

Customers can browse all currently eligible marketplace campaigns and inspect
campaign terms before visiting a Store. Direct Store campaigns remain available
independently of marketplace consent. Refresh details when opening them so
withdrawn or expired campaigns cannot imply a current offer. Coupon validity
and the final discount still depend on the reviewed order.

Marketplace and direct Store campaign cards refresh when the application
returns to the foreground and at least every 30 seconds while active.
Failed reads remove stale cards. Late responses cannot restore a previous
Store's cards or an earlier application state.
