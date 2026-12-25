# Tasks

- [x] Add migration 00106 with the authorized store performance aggregate and activity compatibility delegation.
- [x] Add SQL fixtures for authorization, window boundaries, currency totals, top items and empty stores; wire migration verification.
- [x] Extend OpenAPI, generated bindings and API client with strict validation; add client tests.
- [x] Replace the Merchant activity card with the period-aware performance panel and update browser journeys.
- [x] Run focused verification and record evidence in issue #60.

Implementation was introduced in 972de20. Existing SQL and rendered journey
evidence is recorded in issue #60. The current freshness check is described below.

## Current stock from historical rankings

The Merchant can open current authorized stock details from a ranked item.
The catalogue locates the item by ID, preserves an open editor until dismissed,
and explains when the historical item is no longer in the current catalogue.
The action performs a read only.

Live and fast checks and all Web builds passed. The focused Merchant orders
qualification passed 38 checks, including Chrome navigation from the ranking to
the actual stock read. Cleanup was verified. The first fixture used columns
that belong to the shared catalogue projection; using the historical snapshot
values corrected the fixture. Native interaction remains unverified.

The Merchant overview also shows the number of offers marked for stock review
by the current catalogue response. The count is explicitly described as the
last read, can be refreshed, and opens the existing filtered catalogue.
Unavailable data is distinct from zero. Shared stock can appear under multiple
offers, so the count is labelled as offers.

Live and fast checks and Web builds passed. Focused Merchant orders
qualification passed 38 checks, including Chrome refresh and navigation to the
low-stock filter, plus the ranking-to-stock action. Cleanup was verified.
Native interaction remains unverified.

## Open-screen freshness

- [x] Revalidate the existing Store aggregate while the overview remains open and fence obsolete reads.
- [x] Verify live changes, period switching, revoked access and recovery in the Merchant browser.
