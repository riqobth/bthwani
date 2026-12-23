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
Native lifecycle interaction remains unverified. At that checkpoint, card
refresh was bounded to 30 seconds. Expanded terms revalidated at their expiry.

The card projection now includes effective expiry. The shared feed removes
expired cards before awaiting revalidation. Migration rollback and forward
definitions, SQL eligibility, client validation and browser expiry are covered
by the focused qualification.

Chrome/API qualification passed 23 harness checks in 48.3 s. The isolated
migration qualification passed 573 checks in 6 min 13.7 s, including forward
migration, lock contention, interruption and retry. The focused SQL probe
also exercised the down and up definitions in a rolled-back transaction.
All three affected Web exports and live/fast checks passed. Native lifecycle
interaction remains unverified.
