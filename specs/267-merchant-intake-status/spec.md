# Merchant intake status

The Merchant overview explains the selected Store's publication and order
intake settings using the existing authorized profile and availability reads.
Show independent pause, schedule and service-method blockers with links to
the corresponding settings. A submitted Store awaits review. A draft links to
its editor. Optional appearance is never an intake blocker.

The summary describes the last loaded settings only. Offer stock, payment and
Customer-specific eligibility remain subject to checkout validation. Missing
data is shown as unavailable. Refresh re-reads the authorized settings.

Each overview visit reads the current profile and availability. While open,
the overview revalidates every 30 seconds after the previous read completes.
An obsolete response cannot replace a later visit. A failed read clears the
previous status and allows retry. Opening a repair setting first refreshes the
authorized settings and preserves any unsaved profile draft.

The overview also identifies a catalogue with no enabled offers and opens
the refreshed catalogue for repair. An enabled offer alone does not establish
stock, payment or Customer-specific eligibility. Catalogue signals revalidate
while the overview is open and when intake is manually refreshed.
