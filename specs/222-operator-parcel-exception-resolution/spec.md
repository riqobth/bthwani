# Spec 222: Operator Parcel Exception Visibility and Resolution

## Issue & Scope
- Owning issue: `#57` (independent courier and logistics service journeys).
- Follow-up to: `specs/221-parcel-delivery-exceptions` (`42bb206`, migration `00198`).
- Goal: Allow authorized Operators to inspect parcel delivery exception details (`exceptionReason`, `exceptionNote`, `exceptionCount`, `exceptionAt`) and close an `exception` parcel as `returned` or `cancelled` when captain completion is unavailable or operational resolution is required.

## Reference Basis
- Adapted from Fleetbase courier exception resolution workflows, where dispatchers review failed-delivery context and close unrecoverable jobs while preserving driver and attempt history.
- Preserves BTHWANI ownership: PostgreSQL enforces state transitions, optimistic revision checks, audit preservation, and role authorization; no direct writes outside `logistics`.

## Requirements
1. **Operator Visibility**:
   - Operator parcel list displays Arabic exception reason, optional exception note, and attempt count for parcels in `exception` or `returned` status.
2. **Operator Resolution Transition**:
   - New dedicated transition `logistics.operator_resolve_parcel_exception(target_id, expected_revision, next_status, note)`.
   - Allowed only when `status = 'exception'` and `expected_revision = revision`.
   - Target status limited to `'returned'` or `'cancelled'`.
   - Optional operational note trimmed, max 240 characters, no control characters.
   - Preserves `captain_person_id`, `exception_reason`, `exception_note`, `exception_count`, and `exception_at` for audit history.
   - Missing parcel returns `NULL` (HTTP `404`); revision or status conflict raises `40001` (HTTP `409`); invalid status or note raises `22023` (HTTP `400`).
3. **API & Client Contract**:
   - `POST /operator/parcels/{id}/exception/resolve` (`operationId: ResolveOperatorParcelException`) requiring operator authorization.
   - Generated Go and TypeScript contracts and `@bthwani/api-client` method `resolveOperatorParcelException`.
4. **Operator UI & Recovery**:
   - Rows with `status === 'exception'` offer an `"إغلاق التعذّر"` action opening a modal to select `"تم الإرجاع للمرسل"` (`returned`) or `"إلغاء الطلب"` (`cancelled`) with an optional note.
   - On HTTP `409`, closes modal, refreshes list, and shows Arabic conflict feedback.
   - On `401`/`403`, delegates to existing `onUnauthorized`/`onForbidden` handlers.

## Acceptance Criteria
- DB migration `00199` applies cleanly on fresh and upgraded databases via `tools/locked-migrate/verify.py`.
- SQL fixture proves: invalid status/note rejected (`22023`), non-exception status rejected (`40001`), stale revision rejected (`40001`), missing parcel returns `NULL`, valid `returned` and `cancelled` transitions preserve exception audit fields and increment `revision`.
- Go unit tests cover auth, validation, status codes (`200`, `400`, `401`, `403`, `404`, `409`, `503`), and response invariant checks.
- Chrome journey verifies Operator sees exception details and resolves an `exception` parcel, and Customer sees it move to terminal history.
- `pnpm run check:live`, `pnpm run test:client`, and `operator:build:web` pass.
