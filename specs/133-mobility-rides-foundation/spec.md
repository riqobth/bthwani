# Independent passenger transport / rides foundation (#56)

## Scope
First owner-backed vertical slice of the independent `mobility/` module (`#56`) inside existing Customer, Captain, and Operator apps — no separate Rider app, no Store Order surrogate, and no fabricated fare calculation:
- **PostgreSQL (`00112_mobility_rides.sql`)**:
  - Dedicated `mobility` schema with `mobility.rides` table (no direct privileges granted to `scope_runtime`).
  - `SECURITY DEFINER` functions:
    - `mobility.request_ride(subject, p_area, p_addr, d_area, d_addr, v_class)`
    - `mobility.list_customer_rides(subject)`
    - `mobility.cancel_customer_ride(subject, target_id, expected_revision)` (only from `requested`/`assigned`; optimistic lock `40001`)
    - `mobility.captain_list_rides(subject)` (open requests + captain's own rides)
    - `mobility.captain_transition_ride(subject, target_id, expected_revision, action)` (`accept`, `arrive`, `start`, `complete`; race-safe `FOR UPDATE`)
    - `mobility.operator_list_rides()`
- **Go Module (`backend/internal/modules/mobility/`)**:
  - `GET /mobility/rides`, `POST /mobility/rides`, `POST /mobility/rides/{id}/cancel`
  - `GET /captain/rides`, `POST /captain/rides/{id}/transition`
  - `GET /operator/mobility/rides`
  - Registered under `mux.Handle("/mobility/", productRoutes)` in `backend/cmd/api/main.go`.
- **`@bthwani/api-client`**: `packages/api-client/src/operations/mobility.ts` with strict runtime validation.
- **Operator UI (`apps/operator`)**: `#/mobility` (`نقل الركاب`) oversight panel (`MobilityPanel.tsx`).
- **Customer UI (`apps/customer`)**: `RidesPanel.tsx` accessible via `/?rides=1` and `خدمة نقل الركاب` button in account card.

## Acceptance
- Customer can keep a ride before confirming cancellation. Confirmation applies to
  the reviewed revision. A changed revision requires another review and a lost
  response is reconciled from the owned history without automatically repeating
  the cancellation.
- SQL fixture `backend/database/tests/mobility_rides.sql` passes.
- `python3 -B tools/locked-migrate/verify.py` passes through `v112`.
- Go unit tests in `./internal/modules/mobility/...` pass.
- `./dev live up` remains green offline; `pnpm run check:fast` and `pnpm --filter @bthwani/operator run build:web` pass.
- Focused Playwright checks pass against the running local `preview` environment.
