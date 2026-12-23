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
