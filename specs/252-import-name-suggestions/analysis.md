# Verification

Name suggestions use the existing authorized Store catalogue search. At most
four searches run concurrently, identical titles share a search, and up to
three candidates are displayed. The first search page is ranked locally.
Manual search remains available for other results. A name never selects an
offer automatically.

Unit tests cover deduplication, failure, cancellation and bounded results.
The focused Chrome journey selected a suggested existing variant and verified
that the update still required explicit approval. Live/fast checks, Merchant
Web build and focused HTTP qualification passed. One browser test locator
required correction before the successful run. Native interaction remains
unverified on the locked device.
