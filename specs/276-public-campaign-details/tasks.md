# Tasks

- [x] Share campaign eligibility and expose bounded public reads.
- [x] Add Customer campaign browsing and refreshed details.
- [x] Verify SQL, HTTP and browser journeys.

Open campaign details recheck on foreground and at most every 30 seconds.
The expiry boundary hides terms and revalidates immediately. Failed or withdrawn
reads remove the terms and offer an explicit retry.

Chrome/API qualification passed 21 checks in approximately 37 s. It covered
withdrawn and already-expired responses, an expiry timer with a subsequent
withdrawal, and recovery by retry. Live/fast checks and Customer, Merchant
and Operator Web exports passed. Native lifecycle interaction remains unverified.

The public campaign browser refreshes on resume, explicit request, and the
earlier of 30 seconds or a listed expiry. Failed reads clear the page and
allow retry. Chrome/API qualification passed 21 checks, including list failure
and recovery. Live/fast and Customer Web export passed. Native interaction
remains unverified.

Marketplace featured cards and direct Store campaign cards now share a
foreground and periodic refresh lifecycle. Failed reads remove cards and
late responses from a previous lifecycle or Store cannot restore them.
Chrome/API qualification passed 21 harness checks in 40.3 seconds, including
foreground failure and recovery in both feeds and a delayed earlier response.
Cleanup was verified. Live/fast and Customer Web export passed.
Native lifecycle interaction remains unverified. The card projection has no expiry timestamp, so card refresh
is bounded to 30 seconds. Expanded terms revalidate at their own expiry.
