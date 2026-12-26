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

Cards carry the effective end of eligibility, the earlier of the campaign
and coupon expiry. Remove a card at that boundary even while a new read
is pending. Continue periodic checks for withdrawal and exhausted usage.

## Browser navigation

Opening the campaign list, its next page, or a Store from the list adds a
browser history entry. Browser Back returns to the previous list or marketplace
context. Direct links retain the explicit return to the campaign list.

The marketplace campaign strip opens refreshed campaign terms in place.
Customers can browse all eligible campaigns and visit a Store with the
campaign identifier available for the separate, optional attribution choice.
Banner browsing and campaign browsing have distinct labels.
