# Tasks

- [x] Share eligibility and implement bounded page.
- [x] Add typed HTTP and client contracts.
- [x] Connect Customer browsing and return navigation.
- [x] Verify SQL, HTTP and browser behavior.

Verified with 26 SQL image records, cursor and withdrawal checks, and Customer browser navigation. The focused journey passed 21 checks in 32.8 seconds.

- [x] Revalidate open home and illustrated feeds on foreground, expiry and
  bounded refresh, retaining cursors and rejecting late responses.
- [x] Reuse the lifecycle for campaign pages and verify failure and retry.
- [x] Verify expiry boundaries with five behavioral mutations and exercise the
  Customer Web journey against isolated services.

The lifecycle journey passed 9 harness checks in 20.36 seconds, including
browser assertions for expiry, late responses, failure, retry and pagination.
The five targeted mutations were caught. Customer Android and iOS Metro
exports passed locally. Physical-device behavior remains unverified.
