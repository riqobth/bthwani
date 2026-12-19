# Store staff scoped access grants (#53, #54)

## Scope
Keep **ownership** (`merchants.store_owners` + `identity.store_access_grants`) strictly separate from **delegated employment/staff grants**:
- **PostgreSQL (`00109_store_staff_grants.sql`)**:
  - New `identity.store_staff_grants` table (`store_id`, `person_id`, `role IN ('manager','orders','catalog')`, `granted_by`, `revoked_at`, `revision`, timestamps) with zero direct privileges granted to `scope_runtime`.
  - Owner-enforced `SECURITY DEFINER` functions:
    - `identity.list_store_staff(subject, target_store)`
    - `identity.grant_store_staff(subject, target_store, staff_person_id, staff_role)` (refuses self-grant and invalid role/person)
    - `identity.revoke_store_staff(subject, target_store, staff_person_id, expected_revision)` (optimistic revision conflict `40001`)
    - `identity.store_staff_capabilities(subject, target_store)` (self-read helper)
- **Go (`backend/internal/modules/identity/store_staff.go`)**:
  - `GET /stores/{id}/staff`
  - `POST /stores/{id}/staff`
  - `POST /stores/{id}/staff/{personId}/revoke`
- **`@bthwani/api-client`**: typed operations and strict runtime validation.
- **Merchant UI (`apps/merchant`)**: `الموظفون` section (`StoreStaffPanel.tsx`) to list, grant/update role, and revoke Store staff with explicit confirmation and optimistic locking.

## Acceptance
- SQL fixture `backend/database/tests/store_staff_grants.sql` passes (owner isolation, no staff escalation to owner, revision conflicts, revocation).
- `python3 -B tools/locked-migrate/verify.py` passes through `v109`.
- Go tests in `./internal/modules/identity/...` pass.
- `pnpm run check:fast` passes.
- `merchant-activity-browser.cjs` passes against the running local `preview` environment.
