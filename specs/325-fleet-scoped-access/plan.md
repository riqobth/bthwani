# Plan

1. Trace Fleet reads and writes through the existing Fulfillment permissions
   and distinguish scoped 403 from account revocation and session expiry.
2. Add a Fleet-scoped denial handler that checks the current account before
   invoking the existing global session callbacks. Clear each denied
   authority independently and gate controls on its authorized read.
3. Exercise account checks, type checking and real browser journeys with
   ordinary, granted and revoked synthetic Operators. Record results and
   remaining acceptance with the owning issues.
