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

One pnpm workspace/lock for compatible TS units; Go Modules for backend. Separate build/lock units only when actual lifecycle warrants. Internal dependencies resolve to their current local owners through native workspace/module resolution; prefer direct source consumption or automatically refreshed build outputs when compilation/generation is required. No internal publish/reinstall loop, copied source, manual symlink authority or competing local version. Ensure compatible package/peer resolution and explicit build inputs, and verify actual resolved paths and runtime provenance at consumers. Retain valid native caches without letting stale artifacts mask source changes. Keep ordinary development runnable independently of production deployment systems; do not make the old workspace or research clones build/runtime dependencies. See [local development](DEVELOPMENT.md#continuous-live-development). Go cmd/internal and nested internal as appropriate: outer internal alone does not prevent sibling import. Prefer simple feature organization; routes connect features and navigation, not business authority. Use Expo Router if qualified, share useful UI across all three Expo targets including Web; share design tokens and platform-neutral primitives with Operator. No forced universal renderer or duplicated UI system. Customer public Store links use the same Store route as market discovery; no separate product/host requirement. Prove browser route/reload, SEO, safe API access, native links and responsive behavior. Browser hardware/background limits must be explicit.

## Structural integrity

Every file, package, module, tool and configuration has a real purpose, owner and appropriate location. Organize backend by domain and app source by feature; routing and bootstrap compose rather than own business rules. Use simple files in small domains; split complex domains into cohesive private subpackages only when useful. Do not require identical Clean Architecture layers, arbitrary file/line quotas or names as quality metrics. Names express meaning and are consistent within their owner; generic shared/common/utils/core must not become dumping grounds. Promote into shared packages only when consumers and a stable shared responsibility justify it, without moving business truth from its owner.

One canonical source per contract, rule, logical fact and effective configuration; distinguish logical ownership from replication. Resolve configuration at one explicit owner with typed validation, documented defaults and precedence; separate deployment inputs, secrets and generated artifacts. Reject ambiguous or missing required values. Do not edit generated code by hand. Enforce import/export visibility, direction and cycles through native language/package tools and qualified linting as components appear; review semantic duplication and ownership where tools cannot prove them. Detect and remove dead code, unused dependencies and obsolete paths only after direct, indirect, generated, dynamic, build/runtime and external consumer checks, compatible transition and recovery. No broad refactor solely for symmetry or tool preference.

## Canonical ownership

Candidate boundaries, refined by actual rules and dependencies:
- Identity: stable person, role admission, sessions/grants; resource owners enforce authorization too. Merchant/Store: ownership, membership, publication, market eligibility and operational availability.
- Catalogue: product/variant/attributes and Store Offer, price/unit basis; Inventory: stock identity/location, reservations and movements; Commerce: cart, checkout intent, per-Store orders, final terms and lifecycle. Define transaction coordination for cross-owner invariants. No duplicate stock or orders.
- Fulfillment: dispatch, assignment, custody, delivery/pickup; Mobility: passenger booking, matching and fare lifecycle; Fleet: vehicles, devices, assets and operational tracking. Share primitives only when semantics agree; location privacy and retention.
- Finance: exact financial effects, agreement terms/consent, funding, holds, allocations, collection, reconciliation, settlement and reversal. A qualified adopted ledger may own postings; finance owns policy, not a parallel writable balance. No float for money.
- Communications, notification delivery, support, content/promotions, derived analytics and optional intelligence as needed. FieldMarketer/referral rewards and classifieds deferred; ordinary commerce promotions independent.

API consumers (technical clients, not necessarily Customer actors) use authorized contracts, never backend internals or other apps. Use the canonical [product vocabulary](PRODUCT.md#product-vocabulary) for domain and contract terminology; preserve role, identity and resource distinctions. A domain exports a deliberately small interface; only its owner writes authoritative data, with explicit cross-owner transaction coordination. Platform primitives and bootstrap do not own business decisions. No private cross-domain imports, cycles, hidden cross-owner writes or generic dumping grounds. Native import checks enforce what they can; semantic review covers what static tooling cannot. Temporary compatibility, caches and projections retain source ownership and purpose. Independent security checks at trust boundaries are legitimate defense in depth. Keep local tests beside their owners; cross-domain journeys only in shared tests.

## Data, contracts and integrity

PostgreSQL is leading greenfield candidate, not a pinned choice; qualify spatial needs/PostGIS, adopted components, consistency, backup and cost. Start with one database/ordered migration stream, logical domain ownership and schemas only when useful. Schema names alone do not isolate privileges: define roles, grants, search path, separate migration/user privileges and negative tests. Use SQL constraints, exact money and quantity representation, atomic writes, idempotency and durable readback. Candidate pgx/sqlc and Goose: sqlc generates typed queries, not migrations. No competing ORM/migration authority. Queries at owner; migrations are executable schema truth. Verify fresh create, upgrade, interrupted migration, concurrency and restore; do not mutate applied migrations. Shared data reads must be explicitly authorized.

Canonical OpenAPI for HTTP, explicit owner event/realtime contracts; split via references only when useful. Generate types/clients when beneficial, never hand-maintain a competing schema. Include auth, errors, semantics, compatibility, idempotency, unknown-outcome reconciliation and consumer tests. Transactional outbox or equivalent only when reliability warrants; no dual writes/event bus by default. Money and security changes require independent human review.

## Integrations, failure and resource efficiency

Keep provider-specific adapters at the owner of the external responsibility, with explicit contracts, bounded timeouts, authenticated inputs/webhooks, validation, failure semantics, retries only when safe, idempotency/reconciliation for unknown effects, and recovery/substitution where required. Independent services cannot be assumed to participate in a local SQL transaction; define durable state and compensations or a suitable transactional protocol across that boundary. No universal integration abstraction, broker or distributed workflow engine in advance.

Use structured diagnostic events and correlation across affected components, excluding or minimizing secrets and personal, financial and location data. Measure latency, throughput, resource use, errors/retries, cost and capacity against actual journey requirements and representative data. Profile bottlenecks and optimize queries/indexes and work at owners before adding caches, queues, replicas, processes or services; qualify consistency, failure and restore effects. Use OpenTelemetry or equivalent instrumentation when useful, not a monitoring stack for its own sake. Define measurable operational/recovery objectives (including acceptable data loss and recovery time for admitted persistent data) at actual scope, not invented targets.

## Reference-driven adoption

Use internal-first, best-fit reference-driven engineering. The previous [BTHWANI portfolio](https://github.com/orgs/samriqobth/repositories), including its [central platform](https://github.com/samriqobth/platform) and associated repositories, is the primary discovery reference for existing capabilities, local improvements, contracts, tests and potentially reusable assets. Fleetbase upstream is the original comparative source for relevant fixes, improvements and gaps; compare the corresponding upstream components and revisions, not just the umbrella repository. Specialized and other suitable sources provide alternatives by responsibility. The historical Sambthwani, Samrim and bthwani-work-tracking projects contribute ideas, requirements and experience only.

This is a flexible research priority, not an adoption ranking, mandatory sequential gate, exhaustive census or obligation to use a particular stack. Research independent sources in parallel when useful. Preserve agreed capabilities, compare existing implementations with better alternatives and qualify the best fit (including a new implementation or rejection). Availability, ownership of a fork and repository visibility do not establish operational fitness, copyright ownership or permission to adopt every asset. The new repository remains the sole active product authority.

| Candidate | Potential value |
| --- | --- |
| [Existing BTHWANI](https://github.com/orgs/samriqobth/repositories) | Primary discovery reference: platform integration, Core API/IAM, Storefront, FleetOps, Ledger, Pallet, existing apps, routing and other assets; qualify per responsibility |
| [Fleetbase upstream](https://github.com/fleetbase/fleetbase) | Compare original components, fixes, improvements and capabilities with the existing portfolio |
| [Mercur](https://github.com/mercurjs/mercur) / [Medusa](https://github.com/medusajs/medusa) | Marketplace, catalogue, orders and commerce; assess overlap |
| [Formance Ledger](https://github.com/formancehq/ledger) | Ledger primitives, not all finance |
| [Namma Yatri](https://github.com/nammayatri/nammayatri) | Mobility, matching and fares |
| [ERPNext](https://github.com/frappe/erpnext) | Warehouses, stock, procurement and accounting |
| [Traccar](https://github.com/traccar/traccar) | GPS protocols and tracking |

Search beyond candidates. Learn, Reuse, Adopt, Adapt, Compose, Extend, Improve, Reimplement or Reject by responsibility. Pin exact source revision, inspect code, tests, contracts, migration, resolved dependency evidence and invariants. Analyze source first, resolve needed dependency sources only, run isolated component/runtime verification when needed. Compare actual suitability, direct/transitive licenses, notices, security, performance, maintenance, costs, contracts and recovery before adopting. Do not assume rights from a public repo, translation or independent process. AGPL/GPL obligations, product licensing and ambiguous rights require owner review; no outbound product license chosen yet. Record provenance at owning manifest/notice/decision; preserve attribution. For material adoption identify the responsibility and alternatives (including build/reject), exact source/version and rights evidence, affected contracts/data/consumers, security and failure/recovery evidence, maintenance/update or replacement path and acceptance result. Keep necessary evidence at existing owners, not a research-management engine. Label source-only findings; prove actual integration in BTHWANI before acceptance. Never ship unqualified code or data. A component in another language may be better than rewriting it into Go. Do not run competing commerce/ledger systems; ensure adopted sources/artifacts reproduce independent of lab, old checkout and reference private accounts. The three historical projects are ideas only, never asset imports.

## Decisions and acceptance

Validate choices through real vertical slices, not tool installation. Use proportionate decision notes for material choices, alternatives, evidence and reversal conditions; no ADR per edit. Specific dependencies, supported versions and boundaries are qualified/pinned in native sources. Distinguish binding requirements, preferred defaults, candidates and verified facts; revisit decisions when requirements, risk, evidence or alternatives change, not for uniformity. Product licensing remains an owner decision, not inferred from reference licenses or repository visibility; never publish or adopt assets with unresolved rights. No required final stack migration before first working slice. Follow PRODUCT and DEVELOPMENT for actual acceptance and authorization.
