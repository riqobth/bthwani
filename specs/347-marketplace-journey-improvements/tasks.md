# Tasks

- [x] Observe public customer flows on the connected phone without submitting orders.
- [x] Compare existing product and source responsibilities.
- [x] Add service naming, address swapping and optional search navigation.
- [x] Implement category picker and empty product search navigation.
- [x] Implement optional destination comparison and scoped recovery tests.
- [x] Verify marketplace category, search and navigation in Chrome.
- [x] Verify Captain and Operator mobility journeys in the integrated fixture.
- [x] Verify checkout Web journey in the integrated fixture.

Local working-tree verification on 2026-12-26: `pnpm run check:live` passed
five affected checks. The marketplace browser journey passed in official Chrome
with sandboxing enabled, including closing and reopening the category dialog,
filter selection, paging, search and navigation to وصل لي. A mobile-width
preview was inspected. Bundled Chromium could not start because this host
reported no usable sandbox. The three destination-distance unit tests passed.
After rebuilding Customer, Captain and Operator Web exports, the isolated
mobility-logistics qualification passed 89 checks, including Captain custody,
failed delivery and Operator recovery. The isolated platform-cash qualification
passed 36 checks, including Customer destination mismatch, denied retry, explicit
confirmation and cash receipt, plus Captain and Operator cash readback.
Native location permission qualification remains open.
