# BTHWANI ? Architecture

## Foundation

Independent domain-oriented Modular Monorepo. Prefer a Go modular monolith, one Go module, one transactional SQL database and minimal runnable processes initially (API; worker only when required). This is a qualified starting direction, not a mandate to rewrite external components or to implement every domain up front. No mandatory microservices, DB-per-domain, parallel runtime, global abstraction, mass reference import or scaffolding. Separate processes only for proven responsibility, security, lifecycle or scale benefit.

## Target structure

Create only paths with real content; this is illustrative, not an install checklist.

    apps/customer/       Expo Web, Android, iOS
    apps/merchant/       Expo Web, Android, iOS
    apps/captain/        Expo Web, Android, iOS
    apps/operator/       React DOM + Vite Web
    backend/cmd/        executable entrypoints
    backend/internal/   domain modules and justified platform primitives
    backend/contracts/  canonical HTTP/event sources
    backend/database/   ordered SQL migrations and reproducible fixtures
    packages/           shared client/design/localization when used
    tests/journeys/     cross-owner journeys
    infra/              necessary runtime configuration
    tools/              justified custom tooling only
    docs/
    .github/

One pnpm workspace/lock for compatible TS units; Go Modules for backend. Separate build/lock units only when actual lifecycle warrants. Go cmd/internal and nested internal as appropriate: outer internal alone does not prevent sibling import. Prefer simple feature organization; routes connect features and navigation, not business authority. Use Expo Router if qualified, share useful UI across all three Expo targets including Web; share design tokens and platform-neutral primitives with Operator. No forced universal renderer or duplicated UI system. Customer public Store links use the same Store route as market discovery; no separate product/host requirement. Prove browser route/reload, SEO, safe API access, native links and responsive behavior. Browser hardware/background limits must be explicit.

## Canonical ownership

Candidate boundaries, refined by actual rules and dependencies:
- Identity: stable person, role admission, sessions/grants; resource owners enforce authorization too. Merchant/Store: ownership, membership, publication, market eligibility and operational availability.
- Catalogue: product/variant/attributes and Store Offer, price/unit basis; Inventory: stock identity/location, reservations and movements; Commerce: cart, checkout intent, per-Store orders, final terms and lifecycle. Define transaction coordination for cross-owner invariants. No duplicate stock or orders.
- Fulfillment: dispatch, assignment, custody, delivery/pickup; Mobility: passenger booking, matching and fare lifecycle; Fleet: vehicles, devices, assets and operational tracking. Share primitives only when semantics agree; location privacy and retention.
- Finance: exact financial effects, agreement terms/consent, funding, holds, allocations, collection, reconciliation, settlement and reversal. A qualified adopted ledger may own postings; finance owns policy, not a parallel writable balance. No float for money.
- Communications, notification delivery, support, content/promotions, derived analytics and optional intelligence as needed. Marketer/referral rewards and classifieds deferred; ordinary commerce promotions independent.

Clients use authorized contracts, never backend internals or other apps. A domain exports a deliberately small interface; only its owner writes authoritative data, with explicit cross-owner transaction coordination. Platform primitives and bootstrap do not own business decisions. No private cross-domain imports, cycles, hidden cross-owner writes or generic dumping grounds. Native import checks enforce what they can; semantic review covers what static tooling cannot. Temporary compatibility, caches and projections retain source ownership and purpose. Independent security checks at trust boundaries are legitimate defense in depth. Keep local tests beside their owners; cross-domain journeys only in shared tests.

## Data, contracts and integrity

PostgreSQL is leading greenfield candidate, not a pinned choice; qualify spatial needs/PostGIS, adopted components, consistency, backup and cost. Start with one database/ordered migration stream, logical domain ownership and schemas only when useful. Schema names alone do not isolate privileges: define roles, grants, search path, separate migration/user privileges and negative tests. Use SQL constraints, exact money and quantity representation, atomic writes, idempotency and durable readback. Candidate pgx/sqlc and Goose: sqlc generates typed queries, not migrations. No competing ORM/migration authority. Queries at owner; migrations are executable schema truth. Verify fresh create, upgrade, interrupted migration, concurrency and restore; do not mutate applied migrations. Shared data reads must be explicitly authorized.

Canonical OpenAPI for HTTP, explicit owner event/realtime contracts; split via references only when useful. Generate types/clients when beneficial, never hand-maintain a competing schema. Include auth, errors, semantics, compatibility, idempotency, unknown-outcome reconciliation and consumer tests. Transactional outbox or equivalent only when reliability warrants; no dual writes/event bus by default. Money and security changes require independent human review.

## Reference-driven adoption

| Candidate | Potential value |
| --- | --- |
| [Existing BTHWANI](https://github.com/orgs/samriqobth/repositories) | Existing achievements, capabilities, contracts/tests and qualified assets |
| [Fleetbase](https://github.com/fleetbase/fleetbase) | Logistics, commerce, dispatch, fleet, integration |
| [Mercur](https://github.com/mercurjs/mercur) / [Medusa](https://github.com/medusajs/medusa) | Marketplace, catalogue, orders and commerce; assess overlap |
| [Formance Ledger](https://github.com/formancehq/ledger) | Ledger primitives, not all finance |
| [Namma Yatri](https://github.com/nammayatri/nammayatri) | Mobility, matching and fares |
| [ERPNext](https://github.com/frappe/erpnext) | Warehouses, stock, procurement and accounting |
| [Traccar](https://github.com/traccar/traccar) | GPS protocols and tracking |

Search beyond candidates. Learn, Reuse, Adopt, Adapt, Compose, Extend, Improve, Reimplement or Reject by responsibility. Pin exact source revision, inspect code, tests, contracts, migration, resolved dependency evidence and invariants. Analyze source first, resolve needed dependency sources only, run isolated component/runtime verification when needed. Compare actual suitability, direct/transitive licenses, notices, security, performance, maintenance, costs, contracts and recovery before adopting. Do not assume rights from a public repo, translation or independent process. AGPL/GPL obligations, product licensing and ambiguous rights require owner review; no outbound product license chosen yet. Record provenance at owning manifest/notice/decision; preserve attribution. Never ship unqualified code or data. A component in another language may be better than rewriting it into Go. Do not run competing commerce/ledger systems; ensure adopted sources/artifacts reproduce independent of lab, old checkout and reference private accounts. The three historical projects are ideas only, never asset imports.

## Decisions and acceptance

Validate choices through real vertical slices, not tool installation. Use proportionate decision notes for material choices, alternatives, evidence and reversal conditions; no ADR per edit. Specific dependencies, supported versions and boundaries are qualified/pinned in native sources. No required final stack migration before first working slice. Follow PRODUCT and DEVELOPMENT for actual acceptance and authorization.
