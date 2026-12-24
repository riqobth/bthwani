# Merchant availability recovery

Store availability changes use the existing revision fence. A lost response can
follow a committed change. Retain the exact scoped command until an authorized
read confirms a later revision. Show the current settings and distinguish a
matching result from a conflicting change.

When the revision is unchanged, the outcome remains unknown. The Merchant
can recheck, retry the same command or retain the current settings by advancing
the same revision. Competing commands cannot both commit. Keep recovery scoped
to the current account and Store, and withhold edits on denied access.
