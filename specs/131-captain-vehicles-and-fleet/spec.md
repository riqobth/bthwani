# Captain vehicle profile and Operator fleet oversight (#55)

## Scope
First owner-backed Fleet/Vehicle vertical slice under `fulfillment` (`#55`):
- **PostgreSQL (`00110_captain_vehicles.sql`)**:
  - `fulfillment.captain_vehicles` table (no direct privileges granted to `scope_runtime`).
  - `SECURITY DEFINER` functions:
    - `fulfillment.get_captain_vehicle(subject)`
    - `fulfillment.upsert_captain_vehicle(subject, v_type, v_plate, v_model, v_color, expected_revision)` (resets verification to `pending` on edit; optimistic revision locking `40001`).
    - `fulfillment.operator_list_vehicles()`
    - `fulfillment.operator_review_vehicle(target_captain, expected_revision, next_state, note)` (requires reason on rejection; optimistic revision locking).
- **Go (`backend/internal/modules/fulfillment/vehicles.go`)**:
  - `GET /captain/vehicle`
  - `PUT /captain/vehicle`
  - `GET /operator/fleet/vehicles`
  - `POST /operator/fleet/vehicles/{personId}/review`
- **`@bthwani/api-client`**: `packages/api-client/src/operations/fleet.ts` with strict runtime validation.
- **Captain UI (`apps/captain`)**: `المركبة` tab (`VehiclePanel.tsx`) to view/register/update vehicle details and verification state.
- **Operator UI (`apps/operator`)**: `#/fleet` (`الأسطول والمركبات`) oversight panel (`FleetPanel.tsx`) to list, verify, or reject Captain vehicles.

## Acceptance
- SQL fixture `backend/database/tests/captain_vehicles.sql` passes.
- `python3 -B tools/locked-migrate/verify.py` passes through `v110`.
- Go unit tests in `./internal/modules/fulfillment/...` pass.
- `pnpm run check:fast` and `pnpm --filter @bthwani/operator run build:web` pass.
- Focused Playwright checks pass against the running local `preview` environment.
