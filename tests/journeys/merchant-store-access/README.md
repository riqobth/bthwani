# Merchant scoped Store access — product source candidate

Issue [#2](https://github.com/riqobth/bthwani/issues/2) owns acceptance.
The candidate implements read-only scoped Store access, real synthetic
Kratos sessions and PostgreSQL data, a Merchant UI, authoritative OpenAPI,
typed SQL, ordered migrations and an independent native Goose lock executor.
It does not admit Merchant enrollment, Store creation, production identity,
final authorization or persistent development operation.

Run from the repository root with explicit qualified inputs:
- BTHWANI_GO: Go 1.27.5 executable
- BTHWANI_NODE: Node 24.24.0 executable
- BTHWANI_PNPM: pnpm 12.27.0 native executable
- BTHWANI_SQLC: sqlc 1.31.1 executable
- BTHWANI_OAPI: qualified oapi-codegen 2.9.0 executable (digest checked)
- BTHWANI_TS_OPENAPI: openapi-typescript 7.13.0 executable
- BTHWANI_AIR: qualified Air executable (digest checked)
- BTHWANI_CACHE: prepared gomod, gobuild, pnpm-store, npm-cache, npm-data
- BTHWANI_POSTMAN: optional qualified CLI 1.83.0 executable (otherwise explicitly NOT RUN)

Execute ./dev. The runner uses an isolated source snapshot, readonly
offline builds, synthetic data, loopback addresses and pinned local
PostgreSQL and Kratos images. It checks regeneration, actual runtime,
session and Store boundaries, Web export, Metro and Go changes, and cleans
owned resources. It never deploys. Tool acquisition and a cold independent
bootstrap are not yet qualified. Interactive apply/resume is not provided
by this product runner; its prior qualified lab source is preserved separately.
The existing lab is not an authoritative source or a required code input.

First relocated product candidate: 110 runtime checks, 40 Postman assertions,
exit 0, 87.69s. The root workspace relocation retained the external resolved
lock section byte-for-byte. Go build, vet, SQL generation and strict TS passed.
See issue #2 for exact prior and current evidence.

Remaining acceptance: independent human review under the current AGENTS,
real browser/device UI, final migration/runtime privilege separation,
source-to-runtime and recovery gates for actual persistent development,
full dependency/security/distribution rights, cold bootstrap, domain
composition and product integration. Do not treat these lab-derived
synthetic acceptance fixtures as an authorized production system.
