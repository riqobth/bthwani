# Tasks: Moderated Store reviews

## Phase 1: Foundation

- [x] T001 Add private review storage, scoped commands and bounded reads.
- [x] T002 Connect OpenAPI, Go handlers and validated client.

## Phase 2: User Stories

- [x] T003 Add Customer submission and public review list.
- [x] T004 Add Operator moderation with retry.

## Phase 3: Verification

- [x] T005 Verify access, publication, replay and migration.
- [x] T006 Exercise authenticated Customer and Operator browser journeys.

## Evidence

The migration verifier passed 188 checks. Focused API verification passed
36 checks including rejection and suspended Operator denial. Authenticated
Chrome verified Customer submission, Operator publication, lost-response
retries and public readback. Customer export, Operator build and live checks
passed. Graphify produced 74 nodes and 151 edges. The moderation screenshot
was reviewed and a visible success message was added.
