# Global shopping and orders UX alignment

Live clean-room inspection of Tawseel One (`com.smartapps.tawseel`,
`com.smartapps.tawseeldelivery`, `app.tawseel.businessapp`) on SM-S9280 via REA
`capture-adb-screen` and Craft Anything (`--clean-room`) confirmed three
customer-facing UX opportunities:

1. Global shopping / link-add (`ev_7aa35119`, `ev_6a80c7c8`) offers a quantity
   stepper and immediate inline validation beneath the input, while leaving
   stepper/back/assistant buttons unlabeled for accessibility and mixing cart-link
   copy with a local-delivery ETA (`40 - 60 دقيقة`) next to an international
   shipping window (`18 - 25 يوم`).
2. Empty cart (`ev_bc7ae38d`) leaks background checkout controls into the
   accessibility tree; BTHWANI must keep empty and loading states clean.
3. Orders (`ev_87ca64a7`) places saved carts (`سلاتي`) directly alongside
   orders (`طلباتي`). BTHWANI already tracks store carts in `CartDraftBook`, so
   `CustomerOrders` should surface a session-scoped saved-carts count and quick
   shortcut back to Store carts without duplicating cart logic.

Keep all existing server contracts, checkpoint recovery, quote expiry checks,
session isolation, and BTHWANI identity intact. Do not promise unquoted
international ETAs, require AI for core flows, or invent unsupported payment or
subscription terms.
