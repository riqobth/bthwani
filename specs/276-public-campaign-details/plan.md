# Plan

Share public campaign eligibility across existing projections and paged
discovery and detail reads. Expose bounded public terms without private
redemption or funding evidence. Add Customer browsing and inline detail with
return context. Verify withdrawal, expiry and permission boundaries.

Reuse a shared Customer feed hook for marketplace and direct Store cards.
Fence responses by lifecycle and reader identity, and remove failed results.
The existing card projection lacks expiry, so use a bounded refresh interval
and retain the detail endpoint's exact expiry check. Verify both actual
consumers through foreground, failure and recovery in Web.

Migration 270 adds the existing public projection's effective end time to
both card responses. Extend the HTTP schema and client validation. Schedule
the shared feed refresh at the earlier of expiry or 30 seconds and remove
expired cards before awaiting a new read. Restore the previous projection
in the migration's down section.

## Marketplace entry and attribution

Reuse the existing campaign card and public detail read in the marketplace
strip. Pass the campaign identifier through the existing Store route and leave
attribution opt-in. The synthetic Chrome journey in
`tests/journeys/storefront/campaign-discovery-browser.cjs` checks failed detail
recovery, Store navigation with the identifier, browser return and all offers.
