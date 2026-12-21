# Tasks — 205 Vehicle Safety Holds

- [x] Author `specs/205-vehicle-safety-holds/` (`spec.md`, `plan.md`, `tasks.md`)
- [x] Add migration `backend/database/migrations/00176_vehicle_safety_holds.sql`
- [x] Add SQL regression & invariant test `backend/database/tests/vehicle_safety_holds.sql`
- [x] Verify migration + SQL tests (including concurrent claim vs hold race) on isolated PostgreSQL tmpfs container
- [ ] Commit local checkpoint and record evidence on issue #55
