# Completed ride rating

Issue #56. A Customer can rate their own completed ride once on a scale of one
to five. The rating is stored by Mobility and returned in owned ride history.
Repeating the same rating returns the stored result. A different rating after
commitment conflicts. Other accounts and unfinished rides cannot be rated.
The rating does not change fare, payment or ride status.
If access is denied, clear both loaded history and any outstanding search
results before allowing a reload.
