# Implementation Plan: Required Parcel Pins

**Branch**: `work/typescript-7-qualification-20261223` | **Date**: 2026-12-24 | **Spec**: [spec.md](./spec.md)

## Summary

Enforce owner-approved pickup and drop-off pins for every new parcel request across Customer UI, generated HTTP contract, Go request boundary, API client and PostgreSQL. Remove database write overloads that bypass the rule. Preserve nullable historical rows and role-scoped readback.

## Technical Context

**Language/Version**: Go, TypeScript, SQL/PostgreSQL, React Native/Expo

**Primary Dependencies**: Existing OpenAPI generator, sqlc, API client, Expo map picker

**Storage**: Existing `logistics.parcel_requests` nullable coordinate columns; no backfill or schema `NOT NULL` change

**Testing**: Focused SQL fixture and locked migration runner, Go tests, API client tests, live checks, current Customer Web and integrated isolated Chrome/API/PostgreSQL journey

**Target Platform**: API/PostgreSQL, Customer Web/Android/iOS, and affected Operator/Captain consumers

**Project Type**: Existing full-stack product; no new service or package

**Constraints**: Preserve private offer projections, original request-id retry semantics, history readback, and no-location-permission selection

**Scale/Scope**: Parcel creation validation and its current SQL/API/UI consumers only

## Constitution Check

- Uses the existing Logistics owner, approved Product/audit decision, contracts and Customer/Captain/Operator surfaces.
- Fixes the proven structural bypasses before adding dependent behavior; no duplicate API or database layer.
- Keeps operational writes and enforcement in Logistics/PostgreSQL, with nullable historical data preserved.
- Uses synthetic isolated verification and records remaining native-device acceptance separately.

## Implementation sequence

1. Update the canonical Spec 224 and enumerate all current SQL/API callers and journey checks.
2. Change OpenAPI request pins to required non-null numbers; regenerate Go/TypeScript contracts and update query/test fixtures to the one current 18-argument writer.
3. Add migration `00272_parcel_required_endpoint_pins.sql`: enforce non-null coordinate pairs in the writer, remove 7/8/12-argument overloads, and keep stored columns nullable.
4. Validate Go JSON presence/null explicitly, add required-pin client validation while retaining historical response validation, and require both pins in Customer form copy/interaction.
5. Verify negative and positive paths, exact replay, historical nullable readback, removed SQL overloads, role privacy, and the integrated Customer/Operator/Captain parcel journey.
6. Inspect/stage exact changed files, checkpoint locally, and record elapsed evidence and remaining native acceptance in issue #57.

## Project Structure

```text
backend/contracts/http/openapi.json
backend/database/migrations/00272_parcel_required_endpoint_pins.sql
backend/database/tests/parcel_required_endpoint_pins.sql
tools/locked-migrate/verify.py
backend/internal/modules/logistics/parcels.go
backend/internal/modules/logistics/*_test.go
backend/internal/transport/httpapi/api.gen.go
apps/customer/src/features/logistics/ParcelsPanel.tsx
packages/api-client/src/operations/logistics.ts
packages/api-client/src/generated/api.generated.ts
tests/journeys/mobility/parcel-browser.cjs
tests/journeys/merchant-store-access/qualification/verify_dev.py
```

**Structure Decision**: Extend the established parcel contract, domain writer, applications and focused journey tests in place. No new service, map provider, storage path or abstraction.

## Complexity Tracking

No architecture exception or additional layer is required.
