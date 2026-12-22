# Review existing offers in a catalogue import

A Store owner can explicitly select a matched existing offer for an approved
CSV batch. Show current and proposed price, availability, unit and quantity.
New offers remain selected by default. Existing offers require opt-in. The
catalogue applies each update at its reviewed revision through the existing
catalogue and inventory owners. Stale revisions, tracked stock and custody
restrictions stop the batch with a durable rejection. Previously confirmed
rows remain visible and are never repeated.

The immutable job retains the reviewed item ID, title and revision. The server
checks Store ownership and the matching shared variant before updating.
Fleetbase Pallet's heading-row import at
4b2cb8c38454ea156955d5088e1aa4f93500e744 has no update implementation in
server/src/Imports/ProductsImport.php. Adapt BTHWANI's revision-aware editor
and durable catalogue jobs. No source imported.
