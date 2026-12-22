# Evidence and decisions

The historical import specification described a private creation path that no
longer owns shared catalogue identity. Reuse the authorized shared catalogue
search and idempotent offer command. Fleetbase Pallet's heading-row import
provides a reference for column recognition, with no collection implementation
to reuse. No reference code was imported.

CSV supports saved column mappings, explicit match selection, exact GTIN
matching, duplicate detection and review before creating new offers. Existing
offers link to the revision-aware editor. Approved commands and progress are
stored separately within the account and Store scope. A lost response replays
the identical command. The server remains responsible for authorization and
duplicate prevention.

Four focused tests passed, including failed persistence, rejection, scoped
recovery and replay. Merchant, Customer and Operator Web builds passed.
The shared catalogue Chrome/HTTP journey passed 10 setup checks and verified
two imported offers after losing the second response and reloading. The final
browser run including build took about 44 seconds. Live checks passed in about
12 seconds. The accumulated fast check encountered an unrelated active local
preview listener on port 60283 in two preflight tests. The listener was left
running. Native file selection remains unverified.

Excel workbooks, bulk updates to existing offers, and category suggestions remain
open under issue 24. Stock changes for tracked inventory must use the inventory
owner's allocation and count workflows.

A scoped independent review found stale matches after remapping and ambiguous
minor-unit price display. Re-review clears matches, GTIN equality is enforced,
and the preview formats the actual price. Store refresh responses are fenced
by account, Store and request generation. Browser recovery currently lasts
within the same tab session. Recovery after closing the tab requires a
server-owned draft or other approved durable storage. Browser storage contains
reviewed commands only for the active tab session and is cleared on completion.
