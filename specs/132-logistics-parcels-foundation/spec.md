# Independent courier and parcel logistics foundation (#57)

## Scope
First owner-backed vertical slice of the independent `logistics/` module (`#57`), separate from Store `commerce` orders, with **no fabricated pricing or automatic quotes**:
- **PostgreSQL (`00111_logistics_parcels.sql`)**:
  - Dedicated `logistics` schema with `logistics.parcel_requests` table (no direct privileges granted to `scope_runtime`).
  - `SECURITY DEFINER` functions:
    - `logistics.create_parcel_request(...)`
    - `logistics.list_customer_parcels(subject)`
    - `logistics.cancel_customer_parcel(subject, target_id, expected_revision)` (only from `requested`/`quoted`; optimistic lock `40001`)
    - `logistics.operator_list_parcels()`
    - `logistics.operator_update_parcel(target_id, expected_revision, next_status, q_minor, q_currency, note)` (requires explicit quote amount + currency when transitioning to `quoted`; optimistic lock `40001`)
- **Go Module (`backend/internal/modules/logistics/`)**:
  - `GET /logistics/parcels`
  - `POST /logistics/parcels`
  - `POST /logistics/parcels/{id}/cancel`
  - `GET /operator/logistics/parcels`
  - `POST /operator/logistics/parcels/{id}/status`
- **`@bthwani/api-client`**: `packages/api-client/src/operations/logistics.ts` with strict runtime validation.
- **Operator UI (`apps/operator`)**: `#/logistics` (`الطرود واللوجستيات`) panel (`LogisticsPanel.tsx`) to review requests, issue quotes, and update delivery status.
- **Customer UI (`apps/customer`)**: `ParcelsPanel.tsx` accessible from `CustomerHome` via `خدمة الطرود` (`/?parcels=1`) so customers can request, view, and cancel parcel deliveries without disrupting existing Store navigation.

## Acceptance
- SQL fixture `backend/database/tests/logistics_parcels.sql` passes.
- `python3 -B tools/locked-migrate/verify.py` passes through `v111`.
- Go unit tests in `./internal/modules/logistics/...` pass.
- `pnpm run check:fast` and `pnpm --filter @bthwani/operator run build:web` pass.
- Focused Playwright checks pass against the running local `preview` environment.

## Recovery from an unknown submission result

- A current Customer client assigns an opaque request ID before sending a parcel. Retrying unchanged details with the same ID returns the current receipt for that Customer, including after status updates, without duplicating the parcel. Concurrent identical submissions must converge to one row.
- A retained ID cannot be used to modify the original details. A different Customer may independently use the same ID without seeing another Customer's parcel. Clients without an ID retain the previous behavior during rollout.
- An uncertain result must not lead to automatic replay or a second editable submission. For the active session, the user can explicitly retry the same locked details; transport failure is not proof of rejection. Store only the opaque request ID in platform storage under the verified Customer and environment; do not persist parcel addresses, recipient names, descriptions or session tokens there. On app entry, query the exact owner-scoped receipt without replaying the write. If absent, allow manual re-entry using the same ID; a timeout or 404 is not evidence that the original write failed. A storage failure blocks new submissions rather than silently dropping the recovery key.
- Verify the forward migration from v112, concurrent creation, conflict, owner isolation and replay after a later status, plus browser recovery after a successful write whose response never reached the Customer.

- Verify v114 preserves v113 receipts and that reloading after a lost reply restores the exact receipt without sending another POST or showing another account’s recovery state.
