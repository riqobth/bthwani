# Browse Store orders without fetching the complete history

Owner: [Store Order lifecycle #52](https://github.com/riqobth/bthwani/issues/52).

An active Store owner can switch between all, active and past orders. The
board returns at most 20 orders at once, newest first. An exclusive older-page
cutoff is unaffected by newer orders. Completed-order review and return
actions remain available in history. Unavailable reads hide stale actions
and are distinguishable from a valid empty page.
