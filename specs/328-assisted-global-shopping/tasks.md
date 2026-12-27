# Tasks — Assisted global shopping

Owners: [#91](https://github.com/riqobth/bthwani/issues/91), [#23](https://github.com/riqobth/bthwani/issues/23), [#52](https://github.com/riqobth/bthwani/issues/52), [#55](https://github.com/riqobth/bthwani/issues/55), [#57](https://github.com/riqobth/bthwani/issues/57).

- [x] T001 Inspect owning issue #91 boundaries and separation from parcel transport.
- [x] T002 Add forward migration for `shopping` schema (`00291_assisted_global_shopping.sql`) with separate grants and revision fencing; verified on isolated PostgreSQL `0→291`.
- [x] T003 Complete the PostgreSQL lifecycle through authorized local custody (`00302_shopping_local_groups.sql`, `00303_shopping_group_custody.sql`, `00304_shopping_finance_evidence.sql` in `293883fe`). Financial posting awaits approved terms and provider authority.
- [x] T004 Complete OpenAPI contracts and composition for the receipt, group assignment and custody lifecycle (`293883fe`, `1aef4847`).
- [x] T005 Complete Customer tracking, Operator receipt and assignment, and Captain custody (`293883fe`: `ShoppingDeliveries.tsx`, `ShoppingGroups.tsx`, `ShoppingGroupHub.tsx`, `CaptainShoppingGroups.tsx`, `ShoppingFinanceEvidencePanel.tsx`).
- [x] T006 Qualify SQL, Go, Postman and Real Chrome journeys (synthetic only; no real purchases).
- [x] T007 Record reference evidence, limits and remaining scope in #91.
- [x] T008 Capture a scoped immutable delivery destination, bind new quotes to it, and recover historical requests before purchase. Verify runtime permissions, concurrent edits and attachment, HTTP, Postman and Chrome.
- [x] T009 Remove the unused Go lifecycle state machine. The database owns transitions, and Go validates request and quote values.
- [x] T010 Bind physical hub intake to verified purchase evidence and an active hub grant. Add scoped readback, replay, Operator actions and Customer stage tracking.
- [x] T011 Integrate grouped local assignment with Fulfillment reservations, per-request custody and Captain delivery (`293883fe`; `668 checks passed` migration suite in `e69922aa`).
- [x] T012 Extend the shared vehicle policy to shopping, serialize document changes against eligibility, and require explicit policy review in Operator Web.
- [x] T013 Expose scoped Finance evidence for each verified custody event and accepted quote. Preserve returns across later offers and keep posting dependent on approved terms.
- [ ] T014 Qualify financial posting only after the owner approves commercial terms and provider authority (native device verification is no longer required for issue closure under `docs/DEVELOPMENT.md`).
- [x] T015 Verify compact Customer site choices, saved and one-time addresses, and enforcement of the Operator-managed active site registry across HTTP and runtime SQL. Assisted-shopping Web qualification passed 70 checks.
- [x] T016 Require separately authorized site publication, preserve revision evidence and verify denial, revocation, replay and the Operator recovery journey. The site policy fixture and concurrent revocation check passed; Web recovered a lost publication response without duplication.
