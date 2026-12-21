# Parcel quote approval recovery

Issue [#57](https://github.com/riqobth/bthwani/issues/57).

A Customer must review the current parcel quote before approving it. If the Operator changes the quote during review, reject the stale approval and show the updated terms for a new review. If approval commits and its response is lost, read the durable request and show the result without another approval. Captain access remains gated by the approved, unexpired quote.
