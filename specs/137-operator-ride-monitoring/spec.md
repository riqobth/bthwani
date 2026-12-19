# Operator ride monitoring

Refresh the read-only ride list every 15 seconds while the mobility section
and browser tab are visible. Sequential reads prevent overlapping polls.
Discard responses from a previous section or session. Stop polling on access
denial and clear the displayed rows. On a temporary failure, retain the last
list with a warning and retry automatically.

The synthetic Operator browser test checks failure, recovery and stopping
polls after leaving the section.
