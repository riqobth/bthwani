# Tasks

- [x] Add migration `00198_parcel_delivery_exceptions.sql` and DB test `parcel_delivery_exceptions.sql`.
- [x] Wire v198 into `tools/locked-migrate/verify.py`.
- [x] Update `openapi.json`, `query.sql`, and regenerate `api.gen.go`, `query.sql.go`, and `api.generated.ts`.
- [x] Add `ReportCaptainParcelException` Go handler and unit tests.
- [x] Update `@bthwani/api-client` logistics operations.
- [x] Update Captain, Customer, and Operator parcel panels.
- [x] Verify PostgreSQL migrations (`404/404`), Go tests, client tests (`358/358`), `check:live`, web builds (`captain`, `customer`, `operator`), and Chrome mobility/logistics journey (`73/73`).
- [x] Commit local checkpoint and document evidence on issue `#57`.

Current-branch qualification on `ceda6ada` passed 87 cumulative HTTP and real
Chrome checks in 158.71 seconds using disposable PostgreSQL/Kratos/API and
current Customer, Operator, and Captain Web bundles. The journey covered
quote expiry and changed terms, approval replay after a lost response,
single Captain acceptance, assigned-only destination access, failed-delivery
exception resolution, proof confirmation and recovery, and service-area
retirement. Cleanup was verified; no shared or production data changed.
[Issue evidence](https://github.com/riqobth/bthwani/issues/57#issuecomment-8018045399).
Android/iOS interaction remains unverified and is the next acceptance action.
