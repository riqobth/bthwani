# Design review

The existing aggregate count can silently assign increases to untracked stock
and can reduce available stock without changing the intended lot. Its movement
basis does not fence a lot-only change. A per-allocation count preserves the
same stock owner and reservation evidence. A count cannot include goods already
in delivery custody. Pickup must take the stock lock before changing custody.

The independent stock review identified held-only lots, legacy untracked
reservations, unchanged-total movement revisions and pickup races as required
coverage. Existing aggregate receipts remain readable and replayable.

## Acceptance evidence

The independent implementation-readiness review identified missing allocation
revision fencing, legacy catalogue writes and separate legacy receipt
namespaces. The implementation records a movement on held-lot replacement,
fences catalogue stock edits, and preserves legacy replay before the new checks.
A scoped review was performed; the complete EGM Goldfish sequence was not run.

PostgreSQL qualification passed 491 checks in approximately 346 seconds,
including competing counts, exact replay, custody, held-only lots, branch
isolation, legacy receipts and replacement revisions. Chrome/HTTP passed
52 checks, including lost-response recovery. Postman passed four requests
and 16 assertions. Five targeted SQL mutations were detected. Live and fast
checks and Merchant and Customer Web builds passed. Native behavior remains
unverified. Hosted CodeRabbit review was not run because private source
disclosure was not authorized.
