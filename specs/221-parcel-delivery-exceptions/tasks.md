# Tasks

- [x] Add migration `00198_parcel_delivery_exceptions.sql` and DB test `parcel_delivery_exceptions.sql`.
- [x] Wire v198 into `tools/locked-migrate/verify.py`.
- [x] Update `openapi.json`, `query.sql`, and regenerate `api.gen.go`, `query.sql.go`, and `api.generated.ts`.
- [x] Add `ReportCaptainParcelException` Go handler and unit tests.
- [x] Update `@bthwani/api-client` logistics operations.
- [x] Update Captain, Customer, and Operator parcel panels.
- [x] Verify PostgreSQL migrations (`404/404`), Go tests, client tests (`358/358`), `check:live`, web builds (`captain`, `customer`, `operator`), and Chrome mobility/logistics journey (`73/73`).
- [ ] Commit local checkpoint and document evidence on issue `#57`.
