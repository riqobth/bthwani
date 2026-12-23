# Tasks: Account password change

- [x] T001 Connect native and browser settings flows with CSRF validation.
- [x] T002 Restrict browser proxy routes and add account panels for all roles.
- [x] T003 Verify native change and old-password rejection against isolated Kratos.
- [x] T004 Verify authenticated browser change and reauthentication for all four roles.

## Evidence

Isolated PostgreSQL and Kratos qualification passed 23 focused checks. Chrome exercised Customer, Merchant, Operator and Captain password changes and subsequent sign-in. Native client change and identity readback passed. Expo web exports and the Operator build passed. Graphify extracted the scoped code graph without external services.

Browser password submission now checks the settings flow identity against the
bound product account. Operator uses the same session instance for account
admission, profile and security panels. Rotate it after logout or invalidation.
The current browser qualification is recorded in the owning issue.
