# Tasks: Required Parcel Pins

**Input**: [spec.md](./spec.md), [plan.md](./plan.md), [analysis.md](./analysis.md)

## P1 — one enforceable creation contract

- [x] Confirm every current database and application caller of `logistics.create_parcel_request`; migrate callers off 7/8/12-argument overloads.
- [x] Require four non-null pin values in `backend/contracts/http/openapi.json`, then regenerate Go and TypeScript contract types.
- [x] Add `00272_parcel_required_endpoint_pins.sql`: reject null/missing SQL pairs and drop old callable overloads without changing historical table nullability.
- [x] Add `backend/database/tests/parcel_required_endpoint_pins.sql` to the current migration verification; preserve version-pinned historical fixtures and prove runtime scope, rejection, durable absence, exact intent, historical null readback, and removed overloads.
- [x] Make Go request decoding reject omitted and JSON-null coordinate fields before the handler can treat absent numbers as `(0, 0)`; retain range and pair checks.
- [x] Require both pairs in `packages/api-client/src/operations/logistics.ts` creation validation; retain nullable historical response parsing.
- [x] Require both Customer pins with clear Arabic instructions and disabled submit until both pairs are valid; retain manual entry and endpoint-local reset.
- [x] Extend HTTP/Chrome journey coverage for missing/null/partial rejection, no durable effect, valid creation and readback, exact replay and affected role privacy.
- [x] Run affected verification on the exact branch; record elapsed time, cleanup, limitations and native map acceptance status in issue #57.
- [x] Commit a coherent local checkpoint after inspecting the exact staged diff.
- [ ] Qualify the interactive Web map and obtain the owner-approved provider decision.
- [ ] Verify map touch interaction on authorized compatible Android and iOS devices.
