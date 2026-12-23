# Tasks: Customer support notifications

## Phase 1: Foundation

- [x] T001 Define scoped OpenAPI operations and private notification journal.

## Phase 2: User Story 1 - Review support updates

- [x] T002 Record public events transactionally and implement idempotent acknowledgement.
- [x] T003 Connect the Customer panel and validate API responses.
- [x] T004 Exercise authenticated navigation and fix reopening the selected case.

## Phase 3: Verification

- [x] T005 Run focused authorization, replay and migration checks.
- [x] T006 Verify authenticated browser navigation and live checks.

## Evidence

Graphify scoped extraction produced 72 nodes and 151 edges. The notification handler connects the customer guard, cursor and scoped query. Spec Kit initialized an isolated workspace and supplied the templates used here. The focused API journey passed 35 checks and authenticated Chrome verified navigation after a lost-response retry.

The locked migration verifier passed 183 checks including v88 privileges and
preservation. The API journey passed 36 checks including exclusive pagination.
Customer web export and repository fast checks passed.

Customer support now resets its private view when the client, session or
order scope changes. A notification access check completing after unmount
cannot open a case or acknowledge the notification in the obsolete view.
Live/fast checks and Customer/Operator Web exports passed. The focused
Chrome/API support qualification passed 47 checks, including lost responses
and notification recovery. An in-place session switch during a delayed
notification request and native behavior remain unverified.

A subsequent Chrome regression holds a notification's case-access response,
leaves Support, then releases the response. It verifies that the obsolete
view does not reopen and no notification acknowledgment is sent. The focused
support qualification passed 47 checks with cleanup verified. This covers
view unmount; an in-place account switch and native device behavior remain
unverified.
