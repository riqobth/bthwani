# Plan

Use the Merchants owner for an optional, separately revisioned public point
associated with the already published Store address. An active owner chooses
to publish or clear it. Bind the point to the reviewed profile revision, lock
the profile during writes and clear the point when the profile changes. Lock
the active Merchant, identity link and unrevoked Store grant with the owner.
The point is public on direct Store reads. Publishing it requires a separate
explicit disclosure and has no effect on marketplace or search consent. The
public Store projection includes the point only
when requested and when the Store is eligible for public reading. No private
customer location is included in this projection.

The Customer chooses an address already authorized for the account or grants
a foreground device location request. Discard late responses after selection
or account changes. Keep private points in memory, outside URLs, logs and
analytics. Resolve saved points from the current authorized address list.
Calculate straight-line distances in
the client, preserve unknown locations, and clear private choices on account
changes. Explain the distance basis in the interface.

The [Tawseel One audit](../../docs/audits/COMPETITOR-TAWSEELONE-2026-12-21.ar.md)
records the nearby option. The [navigation plan](../349-marketplace-visual-navigation/plan.md)
records the Fleetbase reference and adoption decision. Store branch pickup
addresses are unsuitable as a universal Store location because delivery-only
Stores need not have a published pickup branch. Geocoding address text would
introduce unverified results and an external disclosure. The owner-published
point avoids both. It is a merchant-provided position, with no independent
geographic verification.

The owner read and write are scoped to the current Store grant. A write
compares both revisions and serializes with profile changes. After an
uncertain result the editor reads the authoritative state before another
write. A stale profile or competing point change requires a fresh review.

Sort the entire filtered result before pagination, with Store ID as the
tie-breaker. Reset pagination when the chosen origin changes. The current
public Store list is already fetched in full, so this adds one public point
per participating Store and a client sort. For a larger catalogue, introduce
a bounded public listing and evaluate privacy-preserving ordering before
changing the data flow. Sending a private origin to the server would require
a separate consent and retention design.
