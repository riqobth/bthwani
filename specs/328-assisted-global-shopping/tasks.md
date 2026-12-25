# Tasks — Assisted global shopping

Owners: [#91](https://github.com/riqobth/bthwani/issues/91), [#23](https://github.com/riqobth/bthwani/issues/23), [#52](https://github.com/riqobth/bthwani/issues/52), [#55](https://github.com/riqobth/bthwani/issues/55), [#57](https://github.com/riqobth/bthwani/issues/57).

- [x] T001 Inspect owning issue #91 boundaries and separation from parcel transport.
- [x] T002 Add forward migration for `shopping` schema (`00291_assisted_global_shopping.sql`) with separate grants and revision fencing; verified on isolated PostgreSQL `0→291`.
- [ ] T003 Implement `backend/internal/modules/shopping/` state machine (domain core + guards + 2/2 Go tests done in `5a6f0c7f`; SQL adapter/composition pending).
- [ ] T004 Wire OpenAPI contract, generated bindings and composition.
- [ ] T005 Build Customer request/quote/tracking flow and Operator sourcing/receipt/grouped-assignment panel.
- [ ] T006 Qualify SQL, Go, Postman and Real Chrome journeys (synthetic only; no real purchases).
- [ ] T007 Record reference evidence, limits and remaining scope in #91.
