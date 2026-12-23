# Tasks 223 — Parcel Payload Attributes

- [x] Spec, plan, analysis written
- [ ] Add migration `00200_parcel_payload_attributes.sql`
- [ ] Add SQL test `parcel_payload_attributes.sql` and wire into `tools/locked-migrate/verify.py`
- [ ] Update `openapi.json`, `query.sql`, and regenerate `sqlc`, `oapi-codegen`, `openapi-typescript`
- [ ] Update Go handler `CreateParcelRequest` and unit tests
- [ ] Export types and helpers in `@bthwani/api-client`
- [ ] Update Customer, Captain, and Operator UIs
- [ ] Extend `parcel-browser.cjs` to exercise structured payload attributes end-to-end
- [ ] Verify migration verifier, Go tests, client tests, web builds, `check:live`, and real Chrome
