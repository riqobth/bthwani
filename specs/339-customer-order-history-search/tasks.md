# Tasks

- [x] T001 Inspect the existing page search and scoped Commerce read.
- [x] T002 Add bounded search to the owner read and HTTP contract.
- [x] T003 Replace page-only filtering in the Customer journey.
- [x] T004 Verify ownership, Arabic matching, pagination and recovery.
- [x] T005 Record evidence and limitations in [#52](https://github.com/riqobth/bthwani/issues/52#issuecomment-8075619217) and [#60](https://github.com/riqobth/bthwani/issues/60#issuecomment-8075619274).
- [x] T006 Verify that a cold signed-in order-history route needs no wallet or checkout attempt reads. The regression failed before the change with those reads returning 403. The isolated Customer browser and API journey passed 16 checks after the correction, including existing search, ownership, paging and recovery.
