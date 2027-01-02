# BTHWANI — Architecture

## Category ownership

The Merchants domain owns the platform discovery category registry and Store
assignment. A discovery category has a typed destination for Stores, «وصل لي»,
rides, assisted shopping or reservations. Only Store destinations can be
assigned as shopping categories to Stores. Service authorization
remains with the service that owns the journey. The Catalogue domain owns the
Product taxonomy, category requests and Product assignment. Both expose read
models to Customer discovery and scoped management operations to Operator and
Merchant applications. Product taxonomy and Store merchandising sections retain
their own identities.

Content owns the immutable, rights-recorded category icon library. Operators
upload PNGs with bounded dimensions and size. The API decodes and re-encodes
them while preserving transparency. Category owners validate library references
within their existing revision and audit operations. Public image access follows
active category references. Built-in icons remain available without an upload.

The Customer service picker is presentation and navigation state in the single
Customer app. Its service keys select canonical routes; they are not the
Merchants discovery-category registry, Product taxonomy, Store assignment or
authorization grants. Show only routes activated for Customer. Persist the
last deliberate choice on-device. Deep links take precedence for that visit
without changing the saved choice. A small code-owned list of complete,
owner-activated Customer routes is the source for picker options. Do not add a
server-backed service registry, feature-flag framework or app per service for
this picker.

Content placement identifies where a banner may be read. Its approved click
destination remains independent. Filter eligible published banners by placement
on the server before ordering and pagination. Preserve rights, schedule,
publication revision and destination eligibility. Paid listing promotion is
not implied by publication or placement. The listing owner controls listing
eligibility and its promotion state, Content owns banner publication and
placement, and Finance owns approved payment terms, ledger effects and
reconciliation.

## Foundation

Each responsibility has one canonical owner for code, configuration, data writes and contracts. Place files and modules at their responsibility owner. When ownership or structure is defective, migrate valid behavior to the correct owner and remove superseded paths after verifying consumers and recovery. Avoid permanent compatibility layers without a demonstrated need.

This ownership rule covers every product artifact, including code, SQL, tests,
fixtures, configuration, scripts, infrastructure, assets, generated outputs and
documentation. Group related artifacts by responsibility and lifecycle. Use the
path assigned to the current responsibility, even when a historical path differs.
Keep generated outputs tied to their authoritative inputs and
generator. Place access declarations with their owning definitions when dependency
order permits, and enforce authorization at the protected operation under
[SECURITY](../SECURITY.md). Preserve legitimate differences in renderer, runtime
or test responsibilities without creating competing authorities.

Do not maintain competing rules, write paths or engines for the same
responsibility. Do not extend a responsibility over a proven structural defect.
If the existing structure prevents a correct implementation, rebuild the
affected responsibility at its canonical owner before adding dependent behavior.
For proven structural catastrophes, replacement and removal of the superseded
implementation are mandatory under the [structural correction procedure](DEVELOPMENT.md#defects-evidence-and-continuous-improvement).
Do not retain the root cause through patches or bypass layers.
Preserve distinct domain rules and valid data. Verify affected consumers and recovery before
retiring the old path. A necessary transition layer must have an owner, a
documented compatibility need and a removal condition. Follow the
[structural correction procedure](DEVELOPMENT.md#defects-evidence-and-continuous-improvement).
Choose the replacement against the actual BTHWANI behavior, Fleetbase and
qualified alternatives. Keep one authority for each responsibility and verify
the affected journey before declaring the replacement complete.

Independent domain-oriented Modular Monorepo. Prefer a Go modular monolith, one Go module, one transactional SQL database and minimal runnable processes initially (API; worker only when required). This is a qualified starting direction, not a mandate to rewrite external components or to implement every domain up front. No mandatory microservices, DB-per-domain, parallel runtime, global abstraction, mass reference import or scaffolding. Separate processes only for proven responsibility, security, lifecycle or scale benefit.

Prefer capabilities already provided by the selected platform, framework or qualified dependencies. For essential product responsibilities, check official platform packages and supported versions proactively. Admit and integrate the appropriate official package when required, including necessary native configuration and rebuilds. Do not assume the base SDK includes every capability or install unrelated packages preemptively. Check the actual behavior against the intended use before adding a dependency, wrapper or custom implementation. Keep shared configuration and behavior at their existing owner. Add custom behavior for a demonstrated gap or a clear overall benefit, and verify it with affected consumers.

## Selected technical foundations

Use these designated defaults for new implementation, rather than reopen a technology contest for each feature. Selection is not dependency admission or a claim of operational acceptance. Pin supported exact versions, direct/transitive rights, checksums or resolved lock evidence at the real build owners once the applicable slice qualifies them. A material incompatibility, unsupported/security-sensitive version or demonstrably superior fit warrants a reviewed change; do not silently substitute a parallel stack.

| Responsibility | Selected default |
| --- | --- |
| Backend runtime and HTTP | Go 1.27 release line, standard net/http routing and middleware; add a framework only for proven unmet needs |
| Relational data | PostgreSQL 18 release line; mature supported baseline rather than immediate major upgrade; qualify PostGIS when spatial behavior needs it |
| SQL execution | pgx/v5 and its pool, explicit transaction ownership |
| Typed SQL | sqlc with pgx/v5, canonical migration inputs and owner queries |
| Schema changes | Goose v3, one ordered SQL migration stream and one serialized authorized executor; no automatic destructive migration |
| HTTP contracts and server bindings | OpenAPI 3.0.x as the conservative common baseline, oapi-codegen for Go net/http bindings; validate actual requests and responses, not just generated types |
| TypeScript API consumption | openapi-typescript and openapi-fetch; one generated contract and scoped transport, no per-app hand-written wire schemas |
| Toolchain and workspaces | Node.js 24 LTS and pnpm 12 release line as initial qualification targets; one workspace and lock, native Go Modules |
| Expo target family | Expo SDK 58 as the starting stable compatibility line, its SDK-selected React/React Native/RN Web versions and Expo Router; validate support, required devices and selected native/UI capabilities together before pinning |
| Operator navigation | React Router for the React DOM/Vite app; no second Expo router |
| Server-state reads and mutations | TanStack Query, scoped query keys, explicit invalidation and native focus/network integration; no authority over committed server effects |
| UI-local state | React state/reducer/context first; no global store unless actual shared-state needs justify it |
| Complex form state | React Hook Form where needed; native/design-system fields and server-owned validation, no duplicate form engine |
| Localization | i18next/react-i18next with Intl for formatting and Expo localization/platform direction integration where applicable; shared terms with feature-owned copy |
| Local storage | Expo SecureStore for appropriate native credentials; Web protected server-managed session cookies when the auth design admits them; SQLite only for justified structured recoverable native data, not default storage of secrets; browser storage only for qualified non-sensitive data |
| Local live development | Air for Go reload, Metro/Fast Refresh for Expo, Vite HMR for Operator, Compose for required infrastructure; validate dependency ordering and safe recovery independently of watchers |
| Verification | Go and PostgreSQL verification as applicable; TypeScript and Biome checks; Web and native journey verification where qualified |

Selection rationale: PostgreSQL supports relational constraints, transactions and spatial extension paths; pgx/sqlc/Goose have separate, complementary responsibilities. OpenAPI generators preserve one wire source across Go and TS. Expo Router uses the existing Expo routing/platform stack. Go's standard HTTP stack, pnpm and native watchers minimize extra infrastructure. TanStack Query manages remote state, not business truth or durable offline commitments. Use selected tools only for actual consumers; never install a catalogue to satisfy this table.

For Customer, Merchant and Captain, prefer qualified official Expo packages for platform capabilities such as images, camera, location, notifications and secure storage. Select versions compatible with the application's Expo SDK and verify the required behavior on affected targets. Use an alternative when the official package cannot meet the requirement or a reviewed comparison demonstrates a better fit. Record material exceptions with their rationale and evidence.

Reference documentation for qualification: [Go release policy](https://go.dev/doc/devel/release), [PostgreSQL support](https://www.postgresql.org/support/versioning/), [pgx/sqlc](https://docs.sqlc.dev/en/latest/guides/using-go-and-pgx.html), [Goose](https://pressly.github.io/goose/), [Go generation](https://github.com/oapi-codegen/oapi-codegen), [TypeScript generation](https://openapi-ts.dev/), [Expo compatibility](https://docs.expo.dev/versions/latest/), [Expo Router](https://docs.expo.dev/router/introduction/), [pnpm](https://pnpm.io/installation), [TanStack Query native integration](https://tanstack.com/query/latest/docs/framework/react/react-native), [Air](https://github.com/air-verse/air). These are source references, not version-lock or test evidence.

Identity/authentication protocol and provider, actual payment/ledger engine, mapping/routing, realtime and specialized storage/integration implementations remain responsibility-specific selections: evaluate existing BTHWANI assets and alternatives before their first use, with exact rights and trust/failure requirements. Do not turn a general-purpose technology preference into an approval of sensitive business implementation, money movement or private-data handling.

## Target structure

This is the owner-approved target layout direction, not an implemented tree, fixed inventory of modules, dependency admission or instruction to scaffold every path. Create only paths with real content needed by ready slices; source candidates may be developed and checkpointed before final acceptance. Names below guide placement; refine candidate boundaries at their owners when evidence warrants. Follow [PRODUCT](PRODUCT.md) for scope and terminology and [DEVELOPMENT](DEVELOPMENT.md) for executable qualification.

~~~text
bthwani/
  apps/
    customer/              # Expo: Web, Android, iOS
    merchant/              # Expo: Web, Android, iOS
    captain/               # Expo: Web, Android, iOS
    operator/              # React DOM + Vite: Web
  backend/
    cmd/
      api/
      worker/              # only when justified
    internal/
      bootstrap/
      modules/
      platform/
    contracts/
    database/
    go.mod
    go.sum                 # when external Go dependencies require it
  packages/
    api-client/
    design-system/
    ui/
  infra/
    dev/
  tools/
    check-docs.py
  docs/
    PRODUCT.md
    ARCHITECTURE.md
    DEVELOPMENT.md
    decisions/             # material decisions when needed
  .github/
    workflows/
      docs.yml
      ci.yml               # when product checks exist
    ISSUE_TEMPLATE/        # when useful
    CODEOWNERS             # real review owners only
    dependabot.yml         # when applicable
  AGENTS.md
  README.md
  SECURITY.md
  package.json
  pnpm-workspace.yaml
  pnpm-lock.yaml
  tsconfig.base.json       # when shared configuration is useful
  biome.json              # workspace lint and formatting configuration
  compose.yaml
  .env.example
  .gitignore
  .gitattributes          # when justified
  .editorconfig           # when justified
~~~

The four application targets are the only active targets. FieldMarketer may later use apps/field-marketer/ when stability and owner activation permit; no app, referral or reward scaffolding before then. LICENSE requires the owner license decision when applicable; it is not a prerequisite to independent authorized source development. THIRD_PARTY_NOTICES.md or other required notices follow actual use and distribution obligations. Never publish or adopt assets with unresolved applicable rights.

| Path | Exclusive organizing responsibility |
| --- | --- |
| apps/ | Role-specific experience, routes, interaction, presentation and device integration; not authoritative business rules |
| backend/ | Domain behavior, access enforcement, transactional authority, data and canonical service contracts |
| packages/ | Proven reusable software, generated clients and shared design/language assets; not a second business engine |
| infra/ | Required runtime/infrastructure configuration, not application code |
| tools/ | Necessary custom tooling only when native mechanisms are insufficient |
| docs/ | Durable product/architecture/development knowledge and material decisions, not a parallel tracker |
| .github/ | Native work coordination, CI and review configuration; not local preview orchestration |

### Backend layout

~~~text
backend/
  cmd/
    api/main.go
    worker/main.go         # optional process
  internal/
    bootstrap/             # composition and lifecycle
    modules/
      identity/
      merchants/
      catalog/
      inventory/
      commerce/
      fulfillment/
      mobility/
      fleet/
      finance/
      content/
      promotions/
      communications/
      notifications/
      support/
      analytics/
    platform/              # technical primitives only
      config/
      database/
      httpserver/
      observability/
      storage/
    transport/httpapi/      # only if shared transport composition warrants
  contracts/
    http/
      openapi.json
      domains/             # split only when useful
  database/
    migrations/
  go.mod
  go.sum
  sqlc.yaml                 # when typed SQL is implemented
  .air.toml                 # when Go reload is implemented
~~~

Use a single Go module initially, with one API executable and optional justified worker; no module per domain or forced service split. Domain-specific HTTP adapters, SQL queries, generated query bindings and tests belong to their domain; shared transport composes routes and protocol concerns, not business behavior. Keep generated HTTP server bindings at their backend transport consumer or domain owner, not as a competing contract. Domain roots expose narrow public Go operations and composition entrypoints. A nested domain internal/ package can hold private storage/adapters; bootstrap outside that domain cannot import its nested internal/ directly. Let the domain compose private adapters through its public entrypoint or qualified dependency injection. Do not weaken Go visibility to simplify wiring.

Example simple domain and complex domain (illustrative contents, not file quotas):

~~~text
backend/internal/modules/
  merchants/
    merchant.go
    store.go
    membership.go
    service.go
    service_test.go
    internal/
      http/
      postgres/
  finance/
    finance.go
    module.go
    internal/
      ledger/              # only if implemented here, not a shadow ledger
      wallets/
      payments/
      agreements/
      commissions/
      collections/
      settlements/
      reconciliation/
      http/
      postgres/
~~~

Refine domains according to actual semantics, not application names. Independent logistics may need logistics/ rather than forcing independent transport tasks into commerce; workforce/ may be justified for employment; geographic reference data, Captain role admission/affiliation/availability, location tracking and privacy must be allocated by actual authority. Optional intelligence and future classifieds/referrals are not initial scaffolds. Ordinary promotions remain independent of the deferred FieldMarketer role. If an admitted external component owns a capability, integrate it through the owning boundary rather than implement a duplicate. Keep adopted artifact/source and required configuration reproducible from controlled qualified inputs.

### Applications and shared packages

Expo Router is the designated router for the three Expo apps. Use src/app/ for routes/layouts and src/features/ for cohesive role-specific features; keep app composition/providers, assets, app.config.ts, package.json and tsconfig.json at the application. Operator uses src/main.tsx, src/app/, src/features/, index.html and vite.config.ts with its own manifest/config. Keep Metro on all Expo targets and Vite only on Operator.

| App feature root | Illustrative feature groups (grow by admitted needs) |
| --- | --- |
| apps/customer/src/features/ | auth, discovery, stores, catalog, cart, checkout, orders, delivery, rides, tracking, addresses, wallet, communications, notifications, support, profile |
| apps/merchant/src/features/ | auth, onboarding, dashboard, stores, catalog, offers, inventory, orders, fulfillment, employees, captains, content, appearance, promotions, agreements, finance, reports, support, settings |
| apps/captain/src/features/ | auth, onboarding, eligibility, availability, opportunities, delivery, rides, navigation, tracking, proof, collections, earnings, wallet, vehicles, communications, notifications, support, profile |
| apps/operator/src/features/ | auth, dashboard, identity, merchants, stores, captains, catalog, inventory, orders, dispatch, mobility, fleet, employees, finance, content, promotions, appearance, support, policies, security, audit, reports, settings |

A feature may start with a few cohesive files (screen, local hook, test). A route connects navigation to the feature. A screen composes the visible sections and coordinates selection and navigation. When a screen owns independent request, recovery or state lifecycles for several domains, move each lifecycle to the feature that owns its UI, with a typed interface for the screen to coordinate it. Keep session and account isolation explicit across these interfaces. A hook must have one cohesive responsibility; moving an entire screen into one hook preserves the same coupling. Keep state with its owner and expose only the operations and read models needed by consumers. For example, Merchant order pagination, transitions and review recovery belong with orders, while catalog creation and stock transfer recovery belong with catalog. The workspace coordinates Store selection and invalidates affected views. Split only for real responsibilities. Do not force components/hooks/services/types subdirectories or duplicate navigation and rules per platform. Store links and discovery share one Customer Store route and feature. Legacy Customer Web and Rider supply qualified capabilities, never additional target apps or domain names. App-specific financial views consume Finance, not separate financial authorities. Resource owners enforce permissions even for Operator.

~~~text
packages/
  api-client/
    src/
      generated/            # derived from canonical contracts
      domains/              # typed operations and validation grouped by owner
      validation/           # shared input and response validation primitives
      read-models/          # views combining data from multiple domains
      client-context.ts     # transport, sessions and deadlines
      index.ts
    package.json
  design-system/            # semantic tokens, brand assets and font registrations
  ui/                       # shared workflows and Expo components in separate source trees
~~~

Keep Expo-only preview state and platform storage adapters with the Expo
consumers. Shared browser account recovery, payout tab isolation and appearance
preview remain renderer-independent under their respective owners in
`ui/src/shared/`. Expo-specific components remain in `ui/src/expo/`. Operator may import only `ui/shared/` exports. Keep authoritative business decisions with the backend domains.

Keep Operator-only UI in apps/operator/src/ui/ or its owning feature until real additional consumers justify extraction. Share design tokens and platform-neutral primitives with Operator; do not force a universal renderer or duplicate token authority. Store-specific appearance/content configuration is authorized backend data, not a second source of code-level design tokens. Use native workspace resolution (for example workspace:* for internal TS dependencies) and test actual local resolution and compatible peer versions. No package merely to fill this layout.

### Design system

Use `@expo/ui` for native controls, including switches, pickers, sliders, menus and sheets, whenever a qualified component meets BTHWANI's design, accessibility and affected Web/Android/iOS requirements. Document exceptions and the chosen alternative when no qualified component meets the need. Use React Native primitives for general layout and product-owned composition. Keep BTHWANI tokens authoritative and use platform-specific Expo UI components only when the universal component cannot meet the need. Avoid adding a parallel general-purpose UI system.

Checkout payment choices use the BTHWANI radio cards. The universal Expo
Picker presents a menu on Android and Web and requires a selected value.
The cards keep all three choices visible, allow an initially unselected state
and expose unavailable choices individually. They use the shared design tokens
and accessible radio semantics.

Adopt, adapt and compose before building. Start affected UI/UX work from relevant qualified reference journeys, screen compositions, design systems and interaction patterns, not improvised blank screens or arbitrary primitive assembly. Recover useful historical BTHWANI design assets; adopt or adapt the most beneficial coherent unit without importing competing architectures, business authorities or unqualified dependencies. New design is appropriate when a genuine gap or better overall outcome justifies it. Preserve verified product behavior and contracts, not deficient presentation or navigation; replace these when warranted. Use proportionate evidence, not exhaustive comparison per edit. BTHWANI owns one product design system, with two designated presentation implementations suited to the actual targets. Select [React Native](https://reactnative.dev/) primitives with product-owned semantic components for Customer, Merchant and Captain (Expo/Metro Web, Android and iOS); use [Expo UI](https://docs.expo.dev/versions/latest/sdk/ui/) only for independently qualified responsibilities; select [Ant Design](https://ant.design/) as the default React DOM/Vite UI foundation for Operator. This is the selected architectural direction, not permission to install arbitrary versions or a claim of verified runtime compatibility. Qualify supported stable versions, exact source and direct/transitive rights, security, peer resolution, required behavior and performance before dependency admission. The owner approved removal of Tamagui following the bounded renderer comparison in [#29](https://github.com/riqobth/bthwani/issues/29). Preserve historical design assets and useful behavior, not a legacy renderer dependency. Native and complex interaction acceptance remain evidence-based. Do not reopen library selection per feature; reconsider only on material evidence of a failed requirement or a superior total-cost alternative.

| Responsibility | Design owner and implementation |
| --- | --- |
| Brand, semantic color/type/spacing/shape/elevation/motion/breakpoints, system/light/dark | BTHWANI design-system/; one canonical source, derived mappings to each library |
| Universal product controls, layout, variants and responsive interaction | React Native primitives and BTHWANI semantic components in ui/src/expo/ when genuinely reusable; adopt qualified reference patterns and feature-specific composition at the owning app |
| Administrative controls, tables, filters, forms, trees and complex desktop workflows | Ant Design with one token/theme mapping in Operator; app/feature-owned composition |
| Camera, location, notifications, secure storage, image/font and other platform capabilities | Qualified Expo SDK/native facilities; not a second design system |
| Platform-native controls and system interaction | Qualified `@expo/ui` components are required for suitable native controls. React Native/Expo Router own their respective layout and navigation responsibilities. Document exceptions and designate one implementation per purpose/surface. |
| Maps, charts, scanner, data-heavy lists and other specialized UI | One qualified solution per actual capability and target, composed with the same design semantics; not a replacement UI kit |

Keep navigation, native permissions, safe areas, keyboard/system interactions and OS accessibility in the appropriate native facilities. Do not wrap every upstream primitive for uniformity, replace a working native capability with a redundant library, or install gluestack, NativeWind or another general UI/styling system in parallel by default. Use a small shared component only when it enforces an actual product semantic, state, accessibility behavior or reused pattern. Use direct qualified library components where sufficient. Approved exceptions must name their responsibility and avoid overlapping authorities. Different implementations for genuinely different renderers or native capabilities are not duplication.

The approved default identity uses pearl white (#F8FAFD) as the dominant canvas and white (#FFFFFF) cards. Ocean blue (#123B65) anchors brand headers, with #28679C as supporting blue, #F76B3C for brand accents, #B9431C for primary actions and #A3DCEB for supporting highlights. Section tints use #EDF4FB. Dark mode uses #101F32 and #192D44 surfaces with readable light text. Published appearance overrides remain scoped to their application or Store. The canonical implementation lives in the design-system tokens and shared appearance resolver.

Use selective frosted navigation with a solid fallback when transparency is reduced or unavailable. The web renderer uses backdrop filtering when supported, and iOS uses the qualified Expo glass effect when available. Keep forms and data tables opaque. The Operator overview uses a decorative wave and existing live metrics. Customer discovery may show the bundled editorial illustration when no published campaign or banner is available.
The owner-requested “premium 2030” direction is an aspirational design brief for a premium, contemporary and tactile product, with restrained translucent or glass-like surfaces where they improve hierarchy and orientation. It is not an external standard or a license to sacrifice usability. Apply it through canonical semantic tokens and renderer mappings. Preserve readable opaque content surfaces, contrast, focus visibility, reduced-transparency fallbacks and modest-device performance. Do not treat glass, gradients, charts, illustrations or motion as decorations required on every screen. Select each by the task and evidence.

Define semantic tokens (surface, text, action, border, focus, status and domain meaning), common typography with Arabic legibility, logical spacing, icon policy, density, responsive breakpoints and reduced motion. Map canonical tokens into the BTHWANI Expo theme and Ant Design ConfigProvider theme/direction/locale; do not maintain independent palettes or duplicate token values in features. Library-derived tokens are not separate sources of truth. Use Arabic/RTL-first, shared terminology and localization, local number/currency/unit formats, and explicit bidi handling for mixed Arabic, Latin, IDs and amounts. Do not blindly mirror map geometry or nondirectional icons. Preserve the same product identity and task semantics, not identical pixels across every form factor. Customer emphasizes discovery and purchase; Merchant emphasizes store management; Captain emphasizes safe glanceable task and navigation flows; Operator emphasizes information density, keyboard access and authorized operations.

Build the coherent experience through typography, semantic color roles, iconography, imagery, responsive layouts, navigation and interaction. Compare historical palettes and other qualified candidates on real screens; neither the initial green nor one-color styling is mandatory. Use one semantic color system, including brand, service, neutral and status colors and real light/dark behavior. Standardize only proven reusable patterns: navigation, forms/validation, feedback, dialogs/sheets, search/filter, lists/tables, cards, statuses and loading/empty/error/denied/offline/retry states. Keep transaction correctness and authoritative permissions at backend owners. Distinguish compiled product design tokens from authorized Store appearance/content data. Merchant and Operator editing surfaces preview the actual Customer rendering contract using validated constrained templates and token overrides, scoped permissions, versioned draft/review/publication, and rollback; no arbitrary executable code, remote CSS or second storefront renderer. The unified editing and simulation direction below defines the admitted need and delivery conditions.

Motion is a first-class design responsibility in the same system: purposeful transitions, micro-interactions, gestures, layout changes, loading/status feedback, haptics, interactive illustrations and data visualization. Depth, gradients, translucency, scroll-linked effects and 3D are options, not required everywhere. Define reusable timing, easing, spring and reduced-motion semantics when useful. Prefer qualified existing platform/component capabilities; compare Reanimated, Gesture Handler, Expo Haptics, Motion, Skia, Rive and Lottie by actual responsibility, compatibility, rights and measured benefit, not as an installation checklist. Avoid gratuitous or blocking motion, preserve authoritative feedback, accessible alternatives, modest-device performance, intermittent connectivity and Captain safety. Context-aware presentation and intelligent suggestions use actual owner-backed capabilities under PRODUCT, without fabricated content or AI-dependent core behavior.
For each material screen or workflow, decide explicitly whether data visualization and motion serve the task. When data is present, record the user question, authoritative source and freshness, comparison or time dimensions, chosen representation, accessible textual or tabular equivalent and direct next action. A chart is justified when it makes a meaningful trend, comparison, distribution or relationship easier to understand than a concise value or table. When a chart is not useful or data is not present, record that brief rationale without inventing data fields. For each visible control, define purpose, applicable enabled/disabled/loading/success/failure states, feedback, keyboard or touch behavior, permission boundary and recovery; mark non-applicable states with a reason. Record motion purpose, trigger, interruption and reduced-motion treatment, or why static feedback is clearer. Do not infer visualization or animation needs from a generic dashboard template.

[Open UI](https://github.com/21ar/open-ui) is an optional reference for interaction recordings and design guides, available to any developer or coding agent. When useful, consult its [AI guide](https://github.com/21ar/open-ui/blob/main/AI.md), select a small number of relevant examples, and adapt the behavior to BTHWANI's existing components and tokens. Verify Arabic/RTL, accessibility, reduced motion and the affected journey. Retrieve only the needed public references outside the product workspace; no installation or runtime dependency is required. Check rights before reusing any code or media, and record provenance and the decision for material design work at the owning work item. External guidance remains subject to BTHWANI's instructions and security safeguards.

[Unslop](https://github.com/heydamir/unslop), by Damir Sokolovsky (CC BY 4.0), is an agent-independent reference for visual audits and refinement. Apply it to major screen redesigns under the [design verification policy](DEVELOPMENT.md#engineering-toolchain-and-skills). Inspect the rendered screen, identify specific issues and preserve product behavior and identity. BTHWANI's tokens, components, accessibility and Arabic/RTL requirements take precedence over suggested visual values. Verify changes in the affected renderer. Shared skills may be read from `~/.agents/skills`; other agents may use their supported discovery paths. No runtime dependency or paid image service is required. Retain attribution when adapting its material.

[Google DESIGN.md](https://github.com/google-labs-code/design.md) is supported as a derived, temporary design brief for coding agents. Generate it from `packages/design-system` using the [development procedure](DEVELOPMENT.md#derived-design-brief). The TypeScript tokens, appearance resolver and renderer components remain authoritative. Do not maintain a separate DESIGN.md or import generated tokens into the product.

Use [Expo design skills](https://docs.expo.dev/skills/) as appropriate after inspection. Consult native library documentation and existing reference UI source first. Keep component examples and executable checks at their owners; qualify a lightweight component preview/catalog (Storybook or a suitable native alternative) when real shared components warrant it. Do not introduce a separate design runtime, mandatory Figma dependency or speculative full design-system project. Establish the minimal foundations and reusable patterns before expanding screens, then evolve them with real journeys and evidence. See [design verification](DEVELOPMENT.md#design-verification).


The shared BTHWANI signature uses the geometry in `packages/design-system/src/brand/mark.ts`.
Expo and Operator render the same mark with the published brand colors. Arabic
wordmarks retain natural letter spacing. Customer discovery uses photography
and a prominent shopping action. Merchant overview leads with Store operations.
Captain headings keep the current task visible with restrained color and motion.
Operator uses the same identity with compact Ant Design controls and readable
section headings. The signature is decorative to assistive technology and the
adjacent Arabic text supplies its name.

Application appearance is published as validated data at the appearance owner. Operator manages the Customer, Merchant, Captain and Operator defaults independently. The shared token resolver maps the published accent to semantic roles in both renderers, derives readable foregrounds and preserves status colors. Application publications may select a qualified font family from the canonical design tokens. Font assets and web/native registrations belong to `packages/design-system/src/brand`; the Expo renderer loads the selected family and Operator maps it into Ant Design. Older publications without a font use Readex Pro. Merchant may set an account-scoped Merchant app accent only while the Operator's published Merchant policy permits it. The server enforces this policy on every write. Personal preferences never change another account or a Store.

The Operator application appearance editor opens isolated experience surfaces in the web applications. Expo owns transient catalog preview state. Shared UI owns validated, origin-checked appearance messages. The surfaces reuse product navigation, offer cards, Store headers and mission presentation with synthetic data. They do not mount authenticated workspaces or execute domain commands. Feature owners retain all writes and publication. Store appearance review is reached from Store review, using its existing search. Merchants edit their Store appearance in Store settings. Global Store publication remains available at the owning API. A global Store publication supersedes earlier individual publications. A subsequent individual publication overrides that global version for its Store. Restoring either scope creates a new publication. Store appearance remains scoped to the Customer Store experience. Public application appearance is cached as validated data for offline startup. Account-specific appearance is loaded only with the authenticated account.

### Unified editing and simulation

Use one editor shell with the actual application renderer and navigation.
Launch it with the authorized application, entity and editing context from
Operator or Merchant workspaces. Share editing controls and preview transport
where appropriate across renderers. The selected domain supplies its supported
fields, validation, permissions and publication workflow. Keep policy
management separate from daily operations and appearance permissions.

Keep proposed values isolated from live state. Evaluate supported scenarios
through the owning domain's calculation rules with explicit proposed values
and controlled inputs. Prevent external effects and production writes during
simulation. Preserve authorization, revision checks, audit and domain-specific
review on actual changes. Revalidate against current state before approval.
Do not introduce a second storefront renderer, duplicate financial rules or
a universal policy interpreter.

Start implementation when the chosen journey has reliable domain contracts,
a faithful application preview and a safe evaluation path. Verify a complete
Operator and Merchant editing journey within their respective permissions,
including denied access, stale revisions and cancellation. Add further policy
evaluations only when their owners can demonstrate meaningful results.

### Contracts, data, tests and runtime placement

Use JSON for every product OpenAPI source, including any referenced fragments. Keep one canonical entry point at `backend/contracts/http/openapi.json`. Split into `domains/` only when useful. Both Go and TypeScript generators consume JSON directly and the Go parity test compares the embedded specification using the standard JSON decoder. YAML offers comments and less punctuation, but switching would require changing that verification path without a demonstrated maintenance gain. Keep a single format. Revisit only for demonstrated engineering benefit and migrate all affected sources, checks and consumers together.

Event/realtime sources stay explicitly owned under backend/contracts/ when needed. Generate Go transport bindings at their consumers and TypeScript API types/client under packages/api-client/src/generated/ when qualified; do not manually duplicate wire types or mistake internal domain types for transport types.

Local market orchestration belongs to the existing development tooling in `infra/dev/`. Domain operations retain validation, authorization and business writes. Development scenarios use the current schema and domain operations. Follow the [local synthetic data policy](LOCAL-DEVELOPMENT-demo-DATA.md).

One database migration stream lives in backend/database/migrations/ with versioned, domain-attributed SQL changes. Use schemas only when useful, not as presumed security isolation. Place SQL queries, repository adapters, their generated bindings and integration tests at the domain owner (for example inventory/internal/postgres/). Do not create a manually maintained second schema. Keep synthetic development seeds separate from persistent state and protected data. Use the selected database, query and migration tooling after exact dependency and runtime qualification.

Within a Go domain, group input decoding, projections, reads and commands by cohesive responsibility when their independent evolution warrants separate files. Keep these files in the owning package unless a private subpackage has a real visibility or dependency benefit. File moves preserve transaction boundaries, authorization and public interfaces.

Place applicable verification beside its owning responsibility. Cross-owner acceptance covers real journeys such as merchant onboarding, checkout-to-delivery and finance reconciliation, including denial and failure paths. Cross-component development-loop tests belong with actual development orchestration or cross-owner verification. Native dependency/import checks and generated-output checks must cover the boundaries they claim to enforce.

Keep the development entrypoint and workspace manifest at the root, unit-specific manifests/build configuration beside their units, compose.yaml as the local infrastructure composition and infra/dev/ for necessary specialized settings. Dockerfiles belong beside their building units when needed. .env.example documents safe required inputs without secrets; runtime values, state, backups and private material remain outside public Git. Do not add a separate dev-engine, production stack or duplicate configuration authority without proven need. The live loop, command qualification and failure recovery are defined in [DEVELOPMENT](DEVELOPMENT.md#continuous-live-development).

### Local infrastructure and deployment boundaries

The tracked [Compose file](../infra/dev/compose.yaml) owns the local PostgreSQL,
Kratos, synthetic mail sink and fixed loopback bridge. PostgreSQL and Kratos
images are pinned by digest. The bridge exposes only the required loopback
ports. Local API, payment simulation, gateway and application processes run
from the workspace under the development lifecycle. Their source and
configuration remain with their owners.

The checkout and profile identify the Compose project, its database volume
and the owned transient services. Profiles share listeners and cannot run
concurrently on the same ports. Local state and credentials are generated
outside the repository. A reset removes only the selected disposable profile
after ownership checks. Startup recreates it. See [local lifecycle](DEVELOPMENT.md#environment-lifecycle).

There is no production container stack in the current repository. If a
deployment requires containers, qualify build units, image inputs and digests,
runtime configuration, secrets, health checks, migrations and recovery at
their actual deployment owners. Keep that environment separate from local
synthetic data and never treat a development Compose run as release evidence.

### First executable slice and growth

The initial tree is the existing governance files plus only the files required to prove a small real journey. For example, if scoped Merchant Store access is selected, grow apps/merchant/, backend/cmd/api/, backend/internal/bootstrap/, the necessary identity and merchants modules, HTTP contract, migration stream, client package if useful, actual manifests, local runtime configuration and tests. Do not create all four apps, all domains, a worker or all shared packages up front. Other ready slices can proceed independently; this example does not choose the first delivery or authorize sensitive integration without applicable review and verification. Develop directly in the product checkout. Verify local edit-to-visible, generation, migration, real consumers, failure/recovery and clean independent build where relevant to the slice; do not block independent code work on a later gate.

One pnpm workspace/lock for compatible TS units; Go Modules for backend. Separate build/lock units only when actual lifecycle warrants. Internal dependencies resolve to their current local owners through native workspace/module resolution; prefer direct source consumption or automatically refreshed build outputs when compilation/generation is required. No internal publish/reinstall loop, copied source, manual symlink authority or competing local version. Ensure compatible package/peer resolution and explicit build inputs, and verify actual resolved paths and runtime provenance at consumers. Retain valid native caches without letting stale artifacts mask source changes. Keep ordinary development runnable independently of production deployment systems; do not make the old workspace or research clones build/runtime dependencies. See [local development](DEVELOPMENT.md#continuous-live-development). Go cmd/internal and nested internal as appropriate: outer internal alone does not prevent sibling import. Prefer simple feature organization; routes connect features and navigation, not business authority. Use the selected Expo Router, share useful UI across all three Expo targets including Web; share design tokens and platform-neutral primitives with Operator. No forced universal renderer or duplicated UI system. Customer public Store links use the same Store route as market discovery; no separate product/host requirement. Prove browser route/reload, SEO, safe API access, native links and responsive behavior. Browser hardware/background limits must be explicit.

## Structural integrity

Every file, package, module, tool and configuration has a real purpose, owner and appropriate location. Organize backend by domain and app source by feature; routing and bootstrap compose rather than own business rules. Use simple files in small domains; split complex domains into cohesive private subpackages only when useful. Do not require identical Clean Architecture layers, arbitrary file/line quotas or names as quality metrics. Names express meaning and are consistent within their owner; generic shared/common/utils/core must not become dumping grounds. Promote into shared packages only when consumers and a stable shared responsibility justify it, without moving business truth from its owner.

Review responsibility boundaries when a change adds another independent lifecycle, permission scope, recovery path or dependency to an existing file. Check whether unrelated changes repeatedly touch the same file, and whether its tests need unrelated fixtures. File length can identify candidates for review and does not determine the split. Keep related invariants together and avoid forwarding-only layers.

Every path is open to correction, including migrations, generated inputs,
verification tools and governance. Assign each responsibility a canonical owner
and meaningful path. When moving it, update imports, generation inputs, runtime
discovery and affected consumers together. Remove the superseded path after
verification. Generated outputs are replaced through their generators. Preserve
applied migration history needed by persistent environments. A complete stream
replacement is permitted under the
[development data policy](DEVELOPMENT.md#development-and-test-data) when all
affected environments can be recreated and no persistent consumer needs the
old history.

The API client exposes a stable package entry point. Keep transport, session handling, deadlines and context propagation at the transport owner. Group typed operations and response validation by domain, with validation at the corresponding domain owner. Compose the public client from those groups without duplicating request or authorization behavior. Do not expose private transport modules as package exports solely to make wiring convenient. Generated bindings remain generated and are excluded from manual file-size judgments.

One canonical source per contract, rule, logical fact and effective configuration; distinguish logical ownership from replication. Resolve configuration at one explicit owner with typed validation, documented defaults and precedence; separate deployment inputs, secrets and generated artifacts. Reject ambiguous or missing required values. Do not edit generated code by hand. Enforce import/export visibility, direction and cycles through native language/package tools and qualified linting as components appear; review semantic duplication and ownership where tools cannot prove them. Detect and remove dead code, unused dependencies and obsolete paths only after direct, indirect, generated, dynamic, build/runtime and external consumer checks, compatible transition and recovery. No broad refactor solely for symmetry or tool preference.

## Canonical ownership

The current Go domain owners live under `backend/internal/modules`. Each
owner controls its writes and contracts. Shared views combine authorized reads
without acquiring write authority over the underlying records.

| Module | Responsibility |
| --- | --- |
| `identity` | Person and account identity, role admission, sessions, Store staff grants and revocation. Resource owners enforce their own access. |
| `merchants` | Merchant and Store ownership, publication, branches, market consent, discovery categories, booking-category eligibility assignments, search-indexing preference and Store operating settings. |
| `geography` | Cities, service areas, city schedules and Customer addresses. Store selection and service eligibility use these facts. |
| `catalog` | Product and Variant identities, taxonomy, images, Store Offers, bundle recipes, catalogue import and price/measurement basis. |
| `inventory` | Physical Store stock, locations, reservations, movements, lots, counts, transfers, stock receipts, bundle assembly, and internal supplier and purchase-order records. |
| `commerce` | Store checkout attempts, independent Store Orders, captured order terms, transitions, returns, Store inquiries, order conversations and their scoped read models. |
| `fulfillment` | Store delivery offers, assignment, custody, proof and arrival, including eligible Merchant requests for externally sold goods; grouped local distribution of shopping requests. Vehicle registry, documents, inspections, safety decisions, fuel and private Captain reminders currently live here. |
| `logistics` | وصل لي requests, quotes, assignment and delivery evidence for point-to-point item transport. |
| `mobility` | Passenger ride booking, matching, fare decisions, trip state and ratings. |
| `shopping` | Assisted global-shopping requests, quotes, purchase evidence and hub receipt. Fulfillment owns distribution groups and individual custody; Finance owns settlement. |
| `finance` | Agreements, wallets, ledger postings, holds, payment allocations, cash coverage and collection, refunds, settlement and payout. It owns the financial effects of the other domains' events. |
| `workforce` | Company and Store employment records, documents and shifts. Employment creates no identity or financial grants. |
| `accounting` | Isolated private Merchant and Company books, business postings, allocations and reports. Finance retains authority over actual platform funds. |
| `promotions` | Coupon and campaign eligibility, funding, redemption and reversal, shared loyalty program rules and points, and synthetic delivery subscription benefit eligibility and usage. Finance owns resulting monetary postings. |
| `content` | Platform banners, category icons, placement and their rights-recorded media. Placement and click destination are distinct. Product and Store media remain with their owners. |
| `appearance` | Application and Store visual settings, drafts, review, publication and restoration. |
| `discovery` | Authorized discovery preferences, favorites and purchase-bound Store and Product ratings and reviews. Catalogue and Merchants remain the owners of offer and Store facts. Commerce captures historical Product identity at order creation. |
| `classifieds` | Personal classified listings, reviewable revisions, 30-day expiry, city-only public visibility, seller opt-in contact reveal, abuse reports and Operator moderation actions. It owns no Store inventory, checkout, order, delivery or payment effects. |
| `reservations` | Bookable offers, time and price terms, availability, per-offer capacity blocks, reservation requests, merchant decisions and cancellation. It owns no payment or ledger effects. |
| `notifications` | Notification delivery, device registration and preferences. Commerce owns order conversation content. |
| `support` | Scoped support cases, investigation, escalation and resolution. Financial and custody changes remain with their owners. |
| `developer` | Integration credentials, webhook configuration, delivery attempts and authorized diagnostics. Domain owners produce the underlying events. |

There is no separate writable Fleet, analytics, intelligence or policy engine.
Fleet operations currently belong to Fulfillment. Derived metrics and
recommendations use the owning domain's facts and permissions. Operator policy
screens compose the owners' authorized workflows. Owner activation for issues
#107 and #108 admits the `classifieds` and `reservations` domains for integrated
implementation in the existing Customer, Merchant and Operator applications.
This activation does not authorize production or commercial launch, paid
promotion, reservation payment collection or an in-app conversation inbox.
Reuse media, category identity, design, identity and notifications through their
existing owners. Finance owns any separately approved future payment effects.
Never represent a listing as a Store Product or a reservation as an ordinary
Store Order merely to reuse a screen or table.

Catalogue owns one Product and Variant model. Visibility belongs to the Product and is global or restricted to one Store. Each Store selects a Variant for one Store Offer and SKU. Inventory owns physical stock and its movements. A GTIN identifies one Variant across scopes. Store proposals and publication consent are reviewed by Operator through Catalogue. Publishing changes the Product scope after verifying the reviewed snapshot, including image digests, and preserves Variant, Offer and stock identities. Private images are available to Operator only for a pending consented publication review. Store access is enforced for search, offers and proposals.

Commerce preserves the requested quantity and accepted price and terms on the order. When fulfillment changes a measured quantity, obtain any required Customer consent through Commerce, coordinate physical stock through Inventory and record financial effects through Finance. Preserve the original references and reconcile uncertain writes before retrying.

Customer checkout and order views compose the authorized read models of their
owners. Commerce coordinates the Store Order, Inventory owns stock commitments,
Promotions owns redemption, Finance owns payment effects and Fulfillment owns
assignment, custody and delivery proof. A displayed estimate or local progress
indicator cannot establish a commitment or a delivery. Review eligibility and
moderation must use the completed experience and preserve the separate review
subjects described in PRODUCT. Trace the existing review contracts and their
consumers before changing ownership or persistence.

Finance captures the approved Captain pay policy on each eligible Store delivery
claim. Confirmation binds to the current claim and verifies the applicable wallet
and cash postings before recording earnings. Repeated confirmation preserves the
same ledger entry. Disposable development rebuilds do not retain a separate
pre-installation pay reconciliation workflow.

Gift credit funding and redemption require ledger postings linked to the
corresponding events. Migration 00538 checks the ordered event history and
the accounts, currency and amounts of linked postings before upgrading.
Unverifiable historical credits require documented financial reconciliation.
The migration never creates balancing entries from a credit's recorded state.
Account balance reconciliation remains a separate Finance responsibility.
Issuing a gift creates a pending record without posting to the ledger.
Finance records the original recipient selection for exact issuance retries.
Pre-upgrade gifts whose original selection cannot be recovered from history
remain accessible by gift ID.
Gift invitations use a one-time secret, stored only as a hash. The recipient
claims it through a currently verified provider session. Finance binds the
provider subject to the linked person and checks that link under lock at
funding. A preselected recipient must match the claimant. Only the payer can
confirm the pending gift and debit the wallet. Claiming creates no hold or
ledger posting. The local Kratos profile verifies synthetic email addresses.
The product's verified-phone identity requirement remains owned by Identity.

The Go `inventory` module (`backend/internal/modules/inventory`) owns Store stock, locations, counts, lots, transfers, expiry review, stock receipts, order stock review, bundle availability previews, and prepacked bundle assembly, backed by its own `sqlc` queries against the `inventory` SQL schema. Inventory also owns Store-scoped supplier records and purchase orders used for internal tracking. Record actual receipts against stock once and track the remaining quantities. Supplier communication, negotiation and settlement are outside scope. Verify the existing paths under #24. The Go `catalog` module (`backend/internal/modules/catalog`) owns product identities, variants, GTINs, images, search, proposals, Store Offers, and bundle recipes/publication against the `catalog` SQL schema. Fleet vehicle and inspection operations currently live in Fulfillment. Personal Captain maintenance reminders are scoped to the authenticated Captain in Fulfillment. They have no Operator workflow or dispatch authority. Inspection records are observations tied to the submitted vehicle revision, not roadworthiness or dispatch authorization. Communication projections currently include Commerce order messages. Allocate further communication or fleet responsibilities by their actual lifecycle and permissions before extracting modules.

Fulfillment must enforce vehicle eligibility at assignment using the current
authorized safety decision and vehicle revision. A maintenance or inspection
decision that establishes ineligibility blocks new assignments for the affected
vehicle until the applicable return conditions are verified. A personal reminder
or an unreviewed observation cannot change eligibility. Preserve evidence and
handle existing custody through the owning exception workflow. Account and
vehicle eligibility remain distinct.

API consumers (technical clients, not necessarily Customer actors) use authorized contracts, never backend internals or other apps. Use the canonical [product vocabulary](PRODUCT.md#product-vocabulary) for domain and contract terminology; preserve role, identity and resource distinctions. A domain exports a deliberately small interface; only its owner writes authoritative data, with explicit cross-owner transaction coordination. Platform primitives and bootstrap do not own business decisions. No private cross-domain imports, cycles, hidden cross-owner writes or generic dumping grounds. SQL routines write only within their owning domain schema and call the owning routine for changes in other domains within the same transaction. The migration checks enforce qualified direct writes and reject dynamic SQL in routines. Native import checks enforce what they can; semantic review covers what static tooling cannot. Temporary compatibility, caches and projections retain source ownership and purpose. Independent security checks at trust boundaries are legitimate defense in depth. Keep local tests beside their owners; cross-domain journeys only in shared tests.

Finance owns cash collection, applicable handover postings, allocation and beneficiary settlement. Fulfillment owns delivery custody and supplies authorized delivery evidence. Platform Captains retain cash and replenish their internal balance through a verified official wallet. Coordinate coverage and collection with Finance without requiring a physical handover to BTHWANI. For models that require a handover, a clearing posting does not create a wallet hold or prove a Merchant payable was posted. Validate the collector model, original collection, any required handover, captured terms and prior postings before atomically recording an allocation once. Reconcile unknown outcomes by original reference and preserve separate custody and settlement readbacks.

### Store activity and booking eligibility

Merchants owns Store publication and activity eligibility. Retain the same
Merchant identity, Store ownership and scoped staff grants for product sales
and bookings. Use one primary activity for the normal setup and review flow.
Support booking-only publication without requiring a category whose destination
is shopping. Keep combined activity available as an optional extension for
Stores that need it. A Store using both activities retains its shopping category
and booking-category assignment independently. Review publication and activity
approval through the owning operations without adding mandatory steps for
every Store.

The Merchant workspace reads eligibility and grants for the selected Store.
Navigation is a convenience and never grants write access. Keep historical
orders and reservations accessible to authorized actors after intake stops.
Shared interface components may be reused where their behavior fits. Commerce
owns Store Orders, Catalogue and Inventory own products and stock, and
Reservations owns booking terms and lifecycle. Finance owns approved financial
effects. Do not create an ordinary Store Order for a reservation.

Reservations must validate dates and current eligibility at commitment and
serialize capacity checks with confirmation. Capacity is currently per offer.
Before allowing several offers to sell the same physical resource, define and
enforce shared capacity for overlapping periods across those offers. Preserve
command identities and durable outcomes on retry. Route booking attention to
authorized Store users through the notification owner without exposing private
contact details.

### Store publication, discovery, delivery and privacy

Store ownership, publication and marketplace discovery eligibility belong to Merchants. Store links and discovery resolve the same Store and catalogue/Offer. Discovery opt-in controls inclusion in discovery. Keep publication, commercial agreement and delivery source independent. Capture the accepted agreement, seller, delivery source, price and fee bases on the order. Changes and withdrawal apply prospectively, preserving existing orders and settlements. A public URL never grants administration access. Merchants owns the separate external search-indexing preference. Public metadata and the initial Store HTML use the same eligible published Store data. The title uses the approved Store name. The description uses the published Arabic About page, normalized and bounded to the metadata limit, with a generated fallback when no About page is published. The Merchant search checklist reads this public projection, published page languages and published media. Its repair actions open the owning settings. Search indexes only eligible published content and distinguishes marketplace inclusion from external indexing.

Checkout rechecks independent Store and Offer schedules after acquiring stock
and Offer locks, using the same wall-clock instant. Platform service hours
are checked on order insertion with the current wall clock. Committed request
replays retain their original result after a schedule closes.

Merchant setup coordinates Identity grants, Merchants' versioned Store draft and publication, Geography's location and service eligibility, Catalogue and Inventory offers and stock, and Finance's owner-approved agreements. The Merchant application presents ordered steps, resumable drafts and owner-provided readiness actions. It does not write another domain's rules. Keep private account contacts separate from explicitly published business contacts. Published location changes follow the existing Operator review path. Publication, discovery consent, order eligibility and financial status remain independently readable. Contact-only publication does not require checkout readiness. Replayed commands must retain their original actor and payload and avoid duplicate Stores. Optional suggestions cannot approve or publish on the Merchant's behalf.

Merchants owns published discovery coordinates and pending changes. Withdrawal
removes public coordinates and pending proposals immediately. A subsequent
point requires Operator review once a point has been published. Unrelated
profile revisions preserve the live point and invalidate pending proposals.
Location decisions retain the actor, time, reason, Store reference and
before/after revisions in an Operator-readable history. Public projections
exclude pending coordinates and decision history. Confirmed orders retain
their captured location.

Store intake readiness reads the authorized Store's suspension, contact-only
setting and marketplace consent alongside Catalogue's current enabled,
saleable and orderable offer facts. The orderable indication is point-in-time
and cannot establish eligibility for a particular Customer, address, branch,
basket or payment. Operator suspension reasons remain private. Contact-only
Stores do not require offers to be published. Failed reads leave readiness
unknown and the workspace provides a retry.

Fulfillment owns task offers, assignment and custody. For ordinary tasks, offer to a configurable number of eligible nearby Captains in bounded rounds, widening only under policy. Reserve COD coverage with assignment and prevent competing acceptance. For local distribution of global shopping orders, an authorized Operator manually selects one Captain for multiple orders; each order retains its own custody and outcome. Store-affiliated Captain membership is separate from task assignment. Mobility and point-to-point logistics own their own lifecycles and require validated map points for both ends where applicable.

Captain Management belongs to the Operator Operations navigation group. It
composes authorized joining-interest, eligibility review and approved Captain
views from their owning domains. Fulfillment owns operational eligibility and
dispatch, Identity owns verified role grants and sessions. A public interest
submission is contact intake only and must not grant either authority. Enforce
scoped Operator access and audit review actions at the owners. Operations
summary links to the same authorized review queue. Order Management retains
daily order actions, and the Policy Center links to applicable domain rules.
Define privacy, retention and abuse controls before public intake activation.

For order work, the Operator composes authorized Commerce, Fulfillment,
Support and Finance reads with the selected order or area. Carry that context
to the owning workspace and preserve the return selection. Reuse owner
operations for permitted inline actions and revalidate authority and state
at execution. Independent reads must identify their freshness and failures
without presenting missing data as zero. Recover uncertain writes through
the owning operation before retrying.

Keep historical Commerce demand aggregates distinct from current Fulfillment
availability and dispatch state. An operational area projection may combine
authorized aggregates with their observation times. Count only eligible,
available Captains with sufficiently fresh presence under the applicable
policy. The Captain opportunity projection must use privacy-preserving
aggregates and exclude individual locations. Task-phase access controls
continue to govern precise locations. Analytics can define measures from
owner facts without acquiring assignment or policy authority.

Merchant Business Management consumes Store-scoped Captain membership
operations. It cannot approve platform standing, grant Identity roles or
access the platform joining queue. A Store invitation and acceptance retain
their own authorization and lifecycle. Operator Operations and Merchant
Business Management use the same owning domain contracts with distinct scopes.

For shopping groups, selection requires the group grant and verified purchase
and hub receipt for each request. Selection alone transfers no custody. On
acceptance, recheck current eligibility and reserve the Captain and vehicle
once for the group. Record each item's hub release, Captain receipt, customer
proof or verified return separately. A pending handoff retains custody until
the authorized receiver confirms it; release the reservation only after all
items are resolved. Keep proof codes private and bind replay to the original
actor, command and payload. Finance reads per-request custody evidence and
posts only under its own captured terms; delivery alone does not settle money.
Historical unverified custody requires physical reconciliation and cannot
create a new assignment or financial entitlement by inference.

Fulfillment serializes location start, write, replacement and stop under the order lock. Stop requires the exact session ID and cannot clear a newer session from another device. Revoked and displaced session IDs cannot restart during the delivery lifetime. Native clients persist start and stop intent before network operations, stop device collection independently, and retain only scoped recovery metadata after logout. Recovery requires the original Captain's authorization. Location read freshness and session expiry remain enforced by the server.

Location revocations are bounded per Captain and delivery. At the bound, new starts fail closed while scoped stops preserve any different active session. A retained marker prevents delayed starts from restoring revoked sessions.

Mobility owns passenger fare estimates, the accepted conditions and any later consent to changes. Persist the accepted terms and reasons for differences with the ride. Enforce consent and current ride authority on the server, and recover uncertain writes by reading the original operation. Location selection may use shared geographic services, but a map selection does not authorize disclosure. Captain onboarding presents requirements from the owning identity and vehicle eligibility authorities. Document capture and review do not grant service eligibility on their own. The [Waslny audit](audits/REFERENCE-INVENTORY.ar.md#waslny) informs interaction design only. Bid matching, automatic acceptance and third-party booking require an approved scope and privacy rules before implementing their authoritative contracts.

Read projections enforce task, role, phase and purpose on the server. Merchants receive preparation information; precise delivery details are released only to the parties that need them for the assigned task, and revoked when no longer needed. A Store relationship does not grant access to all customer addresses, phone numbers or messages. Opportunity maps use aggregated Store areas or broad passenger zones without centering on an individual home. Authorized communication and bell events are scoped to the task and its current participants. Arrival verification starts the countdown, bounded reminders and escalation to Operations. Timer expiry alone cannot cancel, charge or transfer custody. Store data access does not imply marketing consent.

### Payment providers and coverage

Finance owns internal liability balances, COD exposure, fee allocation and settlement. Provider adapters own external protocol translation and verification, including authenticated callbacks and reconciliation by original reference. A confirmed top-up credits the full user amount and records the provider fee separately against the platform according to the agreement. Eligible confirmed earnings can cover COD net of existing obligations and holds, excluding pending or payout-reserved amounts. Financial staff authorize external payouts even when a schedule creates a request. Maintain separate collection, coverage, earnings and payout readbacks. Do not treat a provider timeout as failure or change a verified wallet through self-service.

Use an isolated synthetic provider simulator in Docker for development and tests. WireMock is a candidate for HTTP behavior. Exercise distinct wallet identifiers, ownership checks, fee and limit differences, delayed or duplicate callbacks, failed and unknown outcomes. A single adapter contract allows replacement by a qualified real provider. Simulator responses never authorize production effects. Real provider selection, credentials, contract tests and activation require separate approval.

### Content, promotions and communication ownership

Content owns publication and placement. Appearance owns supported visual settings. Promotions owns eligibility, discount calculation, redemption and funding constraints with Finance and Commerce coordination. Campaigns, when admitted, own audience selection for the communication purpose, scheduling and cancellation. Notification delivery owns channel attempts and preferences. A campaign may reference an offer or published content without acquiring write authority over either. Publishing content or activating a coupon does not implicitly send messages. Keep transactional notifications independent of marketing preferences. FieldMarketer remains deferred under PRODUCT.

Content owns short-video drafts, media rights, review, publication, placement
and takedown. Authorized Operators manage platform Reels centrally and review
Merchant submissions scoped to their own Stores. A Reel references a typed
Store, Product or Offer identity. Resolve public destination eligibility through
the owning domain at publication and read time. Customer discovery consumes
published media and eligible links. Content grants no authority to change
catalogue, pricing, inventory or promotion rules. Keep private previews scoped
to authorized reviewers and record publication decisions.

### Store Order attention ownership

Commerce owns the versioned platform attention policy, the policy captured
at checkout, eligibility and pickup timestamps, and durable deadline events.
An active Operator publishes a revision with a request identity and expected
version. An unconfigured policy has no timed escalation. Acceptance timing
starts on the first observed payment and stock eligibility and resets when
loss of eligibility is observed. Each observed eligibility period has its own
event identity, so prior receipts cannot become actionable again. Pickup readiness is recorded at the actual transition.
No deadline changes order status, custody, stock or financial obligations.

The local server reconciles bounded pages under the order lock. Notifications
owns scoped in-app receipts and per-person read state. Support owns the
system-origin escalation and the authorized Operator's reasoned resolution.
The event and its receipt commit together. Reads recheck current grants and
order state. A resolved escalation records review only. Cancellation and
financial release require their separately authorized domain paths and the
applicable captured terms.

### Basket reminder ownership

Notifications owns the one-shot Customer basket reminder consent and its
in-app receipt. The Customer reviews the current fixed-sale basket across
Stores before opting in. The initial delivery time is 24 hours after server
consent, with delivery on a subsequent authenticated foreground check.
Catalogue rechecks current orderability, prices and purchase limits. A
reminder creates no order, stock reservation, financial entry or external
message. The stored snapshot contains only Store and Offer references and
quantities. Opening the receipt fetches current offers and requires explicit
confirmation before adding missing quantities to the local cart.

The originating device durably records consent and cancellation intent.
Other devices can read the consented snapshot without changing their carts.
Cancellation and delivery serialize on the server. An offline edit or
cancellation cannot reach the server until connectivity returns, so another
device may deliver an already due reminder first. Read back the terminal
result and preserve the receipt in that case. Retain scoped recovery intent
until the server confirms the outcome. Never infer marketing consent.

### Account and communication boundaries

Identity owns the provider-bound account and session scope. Browser writes
require the origin guard and the provider's applicable CSRF protection. Bind
the verified account and captured credential to each operation, including
session listing, revocation and logout. Reject mismatches and invalid
identifiers. Session projections exclude tokens and network addresses.
Use the provider's actual pagination semantics and verify complete, bounded
readback across pages.

Commerce owns order obligations and supplies authorized order context. Commerce owns the shared message journal and per-person, per-role read positions for Store inquiries and order conversations, with separate participant scopes. The Merchant inbox routes to these records without copying them. Support cases and assistant sessions remain separate.
Authorize each read and write against the current order and Store grant.
Serialize writes with order closure and grant revocation. Message identities
make identical retries safe and conflicting reuse fails. Use exclusive
message cursors and monotonic read positions. Support owns its case journal,
public replies and resolutions, private notes and escalation records.
Keep private fields out of Customer projections and generate public
notifications transactionally without duplicates. A support decision does
not write financial or custody state.

Validate response projections and write receipts against the requested
subject, resource and intent. Reject inconsistent latest-message pages or
unexpected private fields. Fence late reads and writes against account,
resource, navigation and foreground changes. A denied read clears private
state. A transient failure hides stale data until reauthorization. Keep
recoverable drafts in session memory and retry uncertain commands with their
original identity.

### Platform policy ownership

The Operator Policy Center composes authorized readbacks of effective and shared rules and links to their owning domain workflows. Policy editors live in their domain workspaces, separately from routine commands where permissions or effects differ. Each domain owns its values, validation, write authority and enforcement. Multiple entry points resolve to the same editor and write contract, preserving the selected scope. Reuse existing Finance agreements, Identity grants, Commerce transitions, Fulfillment custody, Geography eligibility and Appearance publication as applicable. Do not create a parallel policy writer or copy operational state into a central rules engine.

Separate platform rules from Merchant Store settings and daily commands. A local setting may narrow an allowed choice only where the owning domain supports it. The server resolves and enforces applicable constraints at the protected operation. Keep fixed invariants outside editable policy values. For material changes preserve applicable historical terms or decision context as required by the owner. Use revision checks, audit and review proportional to the effect. Add scope, scheduling or versioning where the domain needs them.

When placing or changing a rule, first distinguish business data, local settings, executable rules, agreements, access grants, daily commands and fixed safeguards. Put each in the domain that owns its meaning and lifecycle. An agreement remains with its commercial owner, grants with Identity, and a fixed safeguard with the protected operation. A screen may link to another domain without owning its writes.

For a rule shared across domains, name one responsible owner at the scope covering the affected domains. That owner defines the rule and its changes, while each affected domain enforces the applicable constraints at its own operation. Resolve unclear ownership in the product decision and owning issue before implementing the affected rule. The Policy Center reads authorized domain results and links to the same management workflow. It does not create a second copy of the rule or grant authority to change it.

### Interactive experience and simulation

Expose editing and experiments from the relevant Operator or Merchant workspace when authorized. Reuse the shared experience state, presentation controls and actual product components where their semantics match. Each domain owns its editable values, validation, simulation calculations, permissions and commit operations. A shared experience must not become a second policy, pricing, inventory or financial authority.

Use local synthetic state or authorized read-only evaluation for previews. Multi-step simulations must isolate persistence and external effects. Recheck permissions, current data and revisions at commitment. Offer comparison, reset and accessible reordering where useful, with bounded element types and domain validation. Do not promise exact predictions for external or future events. Routine changes may save directly where the owner permits it.

Local synthetic delivery plans and customer consent are owned by Promotions.
Published plan revisions use explicit synthetic YER minor units. Accepted terms,
scheduled cancellations and command
receipts are durable and immutable. Customer subscriptions retain their accepted
revision through the term. Operator scenario evaluation uses the same plan
versions and an isolated, non-persistent lifecycle. Local market initialization
seeds actual published marketplace Stores and preserves subsequent edits.
Commercial billing and fulfillment remain subject to owner approval. Checkout
integration requires separately verified Finance funding and Commerce evidence.
Finance owns the local synthetic platform sponsorship budget, its immutable
revisions, per-order reservations and releases. Only the local market seeds the
budget. Operators can revise its cap without reducing it below committed
funding. The existing Store threshold funding agreement remains separate.
Commerce must capture the reviewed fee and Promotions must record eligible
usage before sponsorship is activated for checkout.

The local prize wheel uses Promotions for durable campaign and draw evidence.
Local market initialization seeds its virtual point budget without replacing
existing draws. Awards use the shared loyalty tables with a separate
`synthetic_platform` scope. Ordinary loyalty reads and redemption exclude that
scope. The local API requires explicit synthetic mode and does not post money.
Customer readback recovers the original draw, and the Operator sees aggregate
capacity without participant identities. Operator budget changes append immutable
revisions and serialize with draws on the campaign row. Requests retain their
identity for safe replay, and a budget cannot fall below committed awards.
Historical draw snapshots and configured odds remain valid after a reduction.
Commercial activation remains subject
to owner approval.

### Business accounting and employee boundaries

The planned shared business accounting owner manages isolated books,
invoices, allocations, economic postings and derived reports for Merchant
private books and company books. Use the existing Go/PostgreSQL foundations.
Account ownership and authorization are checked on every operation.
The private book belongs to a stable account identity and does not transfer
with Store ownership. Operator grants and Store staff grants cannot read it.
Temporary support grants for accounts, orders or Stores cannot authorize
private books. A dual-role person must independently own the requested book.

Finance remains the authority for actual platform funds and settlements.
Where company accounting recognizes an eligible platform effect, map the
stable source reference and revision to the recognized economic effect.
Apply linked reversals or deltas for changes, reject stale or unverifiable
revisions and reconcile against the source before reporting completeness.
Do not mirror wallet balances or initiate money movement from a private book.
Inventory owns purchase orders and physical receipts. Accounting may reference
them for a supplier invoice without receiving stock again.

Employee administration owns employment and shifts, with no implicit identity,
financial or dispatch grant. Wage entitlements and payments belong to business
accounting, linked to the employee and period with separately authorized reads.
Reports derive from postings and disclose missing opening balances, costs or
other inputs. See the [decision record](BTHWANI-BUSINESS-ACCOUNTING-DECISIONS.ar.md)
for the scope, recovery and correction rules.

## Data, contracts and integrity

Validate decoded API values against their declared runtime types before interpreting state or displaying a financial result. A valid type must also satisfy the state-specific evidence relationships. Keep authoritative validation at the server owner and test malformed responses at the shared client boundary.

PostgreSQL 18 is the selected initial database release line; qualify exact patch/image, spatial needs/PostGIS, adopted components, consistency, backup and cost. Start with one database/ordered migration stream, logical domain ownership and schemas only when useful. Schema names alone do not isolate privileges: define roles, grants, search path, separate migration/user privileges and negative tests. Use SQL constraints, exact money and quantity representation, atomic writes, idempotency and durable readback. Use pgx, sqlc and Goose as designated above: sqlc generates typed queries, not migrations. No competing ORM/migration authority. Queries at owner; migrations are executable schema truth. Verify fresh create, upgrade, interrupted migration, concurrency and restore. Preserve applied migrations needed by persistent environments and follow the [full rebuild procedure](DEVELOPMENT.md#development-and-test-data) for disposable environments. Shared data reads must be explicitly authorized.

Canonical OpenAPI for HTTP, explicit owner event/realtime contracts; split via references only when useful. Generate types/clients when beneficial, never hand-maintain a competing schema. Include auth, errors, semantics, compatibility, idempotency, unknown-outcome reconciliation and consumer tests. Transactional outbox or equivalent only when reliability warrants; no dual writes/event bus by default. Verify money and security changes against the affected invariants under [DEVELOPMENT](DEVELOPMENT.md#work-and-acceptance). Preserve financial authorization and operational separation of duties.

Money display uses the shared `packages/api-client/src/domains/finance/money-display.ts`
precision mapping. Its source is the [SIX ISO 4217 List One](https://www.six-group.com/dam/download/financial-information/data-center/iso-currrency/lists/list-one.xml)
snapshot published 2026-09-17 with SHA-256
`33139b438657d1cee116ba737807ea71d19d6de4b90f799a09c56f0cc6a1b0ff`.
Review the mapping when the currency data changes. Use exact integer parsing
and formatting. Locale display defaults do not determine the monetary scale.

### Store order cancellation

Commerce owns the versioned cancellation policy and snapshots the published
version on checkout. Operators publish explicit phase choices with a revision
and a replayable request identity. Later publications do not change existing
orders. An absent policy requires support review. No cancellation fee is
assessed automatically.

Customer cancellation and Merchant rejection share an order-locked command.
Check the current actor, revision, captured policy, fulfillment custody and
Finance evidence before changing stock or order state. Active offers and
committed custody block direct cancellation. An expired unclaimed offer can
be withdrawn in the same transaction. Finance confirms an uncollected hold
release or an unpaid state before Promotions restores the redemption.
Uncertain or collected funds require separate authorized review. Retain the
actor, revision, policy and financial effect as immutable decision evidence.
Readers expose the expected effect and deny reasons before confirmation.
Replays return the recorded result only for the original authorized actor.

### Unavailable Store order items

Commerce records a Merchant's proposed whole-line removal against the order
revision. The authorized payer accepts or rejects the exact revised total and
payment allocation. Keep checkout facts immutable and project the effective
lines and economics from accepted decisions. A repeated request returns its
recorded outcome. Changed payloads, stale revisions and unauthorized actors
cannot change the order.

Fulfillment serializes the change with delivery transitions. An assigned or
authorized delivery can retain its assignment before pickup. A live unclaimed
offer or transferred custody blocks direct removal. Inventory validates the
remaining reservation and lot evidence before proposing and accepting a change.
Removed unavailable units do not return to saleable stock. Promotions evaluates
the captured coupon terms against the remaining lines. Finance records eligible
wallet releases and cash reservation changes with the original references.
Unproven allocations and unsupported measured or zero-total changes require
authorized review. Preserve the effective order in settlement and return evidence.

### Variable-measure order adjustments

Commerce owns immutable requested quantities and price snapshots. A Merchant
proposal records the measured quantities, captured rate and currency, exact
line amounts, discount and delivery components, total and order revision.
Proposals have no stock or financial effect. The current payer must accept the
exact proposal and payment allocation. A new proposal invalidates older
unaccepted proposals. Record decisions and request receipts against the actor,
order, proposal revision and payload. Read back the original result after a
lost response. A repeated identity with a changed payload fails.

Support acceptance only before an active delivery offer, assignment or custody.
Serialize acceptance with offer, assignment, cancellation and payment changes
using the order lock. Recheck the current Store grant, payer identity, order
state and proposal under the transaction locks. Follow the existing identity
and order lock ordering, then lock affected stock and Finance accounts in
stable order. Verify that ordering against every affected writer.

Inventory owns the reservation and its lot allocations. Record uniquely
identified, append-only adjustments against the existing reservation. Reserve
or release only the difference, preserving lot and expiry evidence. Reject
insufficient eligible stock. Promotions owns discount recalculation and any
funding or budget change under the captured terms. Finance owns balanced
adjustment postings for an existing hold and the explicitly accepted wallet
and cash shares. No cash has been collected at this stage. Recheck available
funds and exact currency amounts. A zero difference creates no monetary
posting. Reject unsupported allocations before committing any effect.

Expose one effective order economics projection built from the original
snapshot and accepted adjustments. Holds, cancellation, cash coverage,
qualification, settlement, commission, coupon reversal and inspected refunds
must use that projection and the corresponding journal evidence. Retain
original postings and terms. Refund only the affected accepted quantities and
actual payment shares. Reject a partial allocation without an exact approved
calculation. Update all affected readers and verify concurrent assignment,
stock claims, cancellation, retries and durable readback before enabling the
capability. Existing fixed-pack and historical orders retain their meaning.

## Integrations, failure and resource efficiency

Keep provider-specific adapters at the owner of the external responsibility, with explicit contracts, bounded timeouts, authenticated inputs/webhooks, validation, failure semantics, retries only when safe, idempotency/reconciliation for unknown effects, and recovery/substitution where required. Independent services cannot be assumed to participate in a local SQL transaction; define durable state and compensations or a suitable transactional protocol across that boundary. No universal integration abstraction, broker or distributed workflow engine in advance.

Use structured diagnostic events and correlation across affected components, excluding or minimizing secrets and personal, financial and location data. Measure latency, throughput, resource use, errors/retries, cost and capacity against actual journey requirements and representative data. Profile bottlenecks and optimize queries/indexes and work at owners before adding caches, queues, replicas, processes or services; qualify consistency, failure and restore effects. Use OpenTelemetry or equivalent instrumentation when useful, not a monitoring stack for its own sake. Define measurable operational/recovery objectives (including acceptable data loss and recovery time for admitted persistent data) at actual scope, not invented targets.

Operator development administration is the authorized surface for integration management. Evaluate API credentials, webhook configuration and delivery, event and request diagnostics, and socket visibility against actual integration needs. Credential authority, event production and delivery remain with their owning backend domains. Enforce scoped authorization and audit, minimize sensitive diagnostics and protect secrets. Store order integrations use a verified `orders:read` credential bound to a canonical `store:<id>` scope. Commerce owns the bounded, minimal order projection and emits `order.created` and `order.status_changed` snapshots in the order transaction. Developer owns scoped endpoint selection, signed delivery, retry and diagnostics. Credential rotation replaces the active key atomically, preserving scope and expiry. The previous key stops authenticating immediately. Management changes record immutable, secret-free actor, scope, resource and revision evidence. Event identifiers remain stable across retries. Delivery leases are claimed one at a time. An expired lease records an unknown outcome and consumes an attempt before a bounded retry. Revocation invalidates pending claims and dispatch rechecks endpoint authority. A request already authorized and in flight can still reach its destination after revocation. Receivers must deduplicate by event identifier. Credential and endpoint lists use scoped keyset pagination. Rotation stores the replacement link for targeted recovery. Credential and webhook creation use a caller-generated request identifier. Authorized recovery resolves the exact resource or closes an absent request with a durable tombstone, preventing a late creation from taking effect. The integration projection excludes customer and payment details. A credential's scope is checked against its active authority on each read. A separate developer engine is unnecessary. The Fleetbase reference and acceptance work are tracked in [#89](https://github.com/riqobth/bthwani/issues/89).

### System observability

Platform runtime owns instrumentation, collection and the read-only diagnostic
projection. Domain owners retain business decisions and writes. Operator reads
the projection through a scoped, authorized API and never queries PostgreSQL
or monitoring endpoints directly. Developer administration remains responsible
for integration credentials and webhook delivery diagnostics. Identity owns
admission and revocation of a distinct platform technical read grant, subject
to authorized policy management. Check the current grant on each diagnostic
operation and audit access at the owning API without sensitive payloads. Store,
business and Developer diagnostics grants do not confer platform access.
Grant provisioning and protected activation require owner-approved scope.

Use OpenTelemetry instrumentation for Go request and dependency traces and
metrics, with bounded route templates and error classes. Use Prometheus for
time-series metrics when historical collection is needed. PostgreSQL
`pg_stat_statements` provides cumulative query aggregates when enabled, and
pool statistics and database wait information expose pressure. Use a restricted
read-only collector credential and project only bounded, safe query families
and aggregate measurements. Never expose SQL text or database query IDs in
the Operator API or metric labels. Do not grant broad database administration
rights to the application. Qualify extension installation, preload configuration
and collector privileges in each environment. A trace or log store requires its
own qualified retention and access controls. Grafana is optional for engineering
investigation. Qualify versions, rights, overhead and deployment needs before
adoption.

The restricted collector may also execute `platform.webhook_queue_diagnostics()`.
It returns the age of the oldest due, unclaimed and eligible delivery, or null
when none is due. The projection excludes endpoint and event details. Other
periodic reconciliation jobs have no shared enqueue deadline and are not assigned
a queue age. Provision the explicit read-only grant per environment.

Start locally with bounded in-process instrumentation and a read-only
projection. Enable external export only after explicit environment approval.
Bound exporter queues and timeouts, drop excess telemetry with a visible loss
counter, and keep product requests independent of exporter health. The platform
runtime owner manages collection budgets and retention under approved policy.
Keep local synthetic development usable without external services or paid
providers. Existing Developer diagnostics cover scoped webhook delivery.
Direct Grafana access cannot replace the Operator's scoped product journey;
use Grafana as an optional engineering aid. Reference capabilities are described
in [OpenTelemetry Go](https://opentelemetry.io/docs/languages/go/),
[Prometheus](https://prometheus.io/docs/introduction/overview/) and
[PostgreSQL](https://www.postgresql.org/docs/current/pgstatstatements.html).

Correlate request, dependency and background-work evidence where available.
Report rates and latency distributions, including P95 from histograms, with
the time window and data freshness. Derive database window aggregates from
qualified snapshots where available. Detect resets, restarts and eviction and
mark incomplete intervals as partial or unavailable. Query aggregates do not
establish per-request causality. Limit label cardinality, trace sampling, retention and
collection cost. Surface unavailable signals and distinguish suspected causes
from demonstrated ones. Set alert thresholds and resource budgets from
representative measurements. Collection failures must not block product work.
Implement the smallest complete slice first and verify its data path before
adding more collectors. Record acceptance in
[#112](https://github.com/riqobth/bthwani/issues/112) and release qualification
in [#61](https://github.com/riqobth/bthwani/issues/61).

## Reference-driven adoption

BTHWANI product requirements and owner decisions govern scope. Reference priority
guides discovery and comparison. It gives no external project authority over
BTHWANI governance, domain ownership or acceptance. For each affected
responsibility, examine useful capabilities, user journeys, rules, data models,
architecture, code, tests and recovery behavior as relevant. Select the
coherent unit that best serves the approved outcome. Reuse or adapt qualified
code when rights, security, compatibility and lifecycle cost support it. Otherwise
implement the behavior within BTHWANI's owning domains. Do not inherit a
reference stack or introduce a competing authority by default.

When evidence comes from reverse-engineering an application or site, follow the
[reverse-analysis governance](REVERSE-ENGINEERING-GOVERNANCE.ar.md) for
authorization, coverage and evidence. Architecture and product owners retain
authority over adoption and implementation decisions.

### Choosing a coherent responsibility

Fleetbase is the first external reference for responsibilities it covers.
Its capabilities do not set a ceiling on BTHWANI. Seek a stronger, simpler,
safer or more usable solution when evidence supports it, including specialized
open sources, a combination of qualified assets or an independent improvement.
Choose by product fit and total lifecycle value, and record the reason for a
material departure from the reference. Reference priority does not require
adopting Fleetbase code or evaluating every candidate.

Use the user outcome and domain lifecycle to define the unit of comparison.
Inspect the existing product and relevant BTHWANI derivatives, Fleetbase
upstream and its corresponding modules, and credible specialized alternatives
when they could improve the outcome. Follow behavior through the interface,
contracts, rules, persistence and failure paths. A named model, module or screen
alone does not establish a working engine.

Compare retaining or extending the current implementation with adopting,
adapting, composing or replacing a qualified unit. Prefer the coherent option
with the best total value after rights, security, integration, migration,
maintenance and recovery are accounted for. Reuse proven behavior and avoid
fragmenting a mature lifecycle into unrelated edits. A unit may cross multiple
owners and applications while each domain retains its own write authority.
Record material differences and the choice in the owning work item. Research
and isolated probes should resolve material uncertainties, with a clear stopping
point once the decision has sufficient evidence.

For a comprehensive comparison, examine capabilities in both directions.
Identify reference capabilities missing or weaker in BTHWANI and BTHWANI-only
behavior that must survive replacement. Compare equivalent capabilities by
their actual lifecycle, contracts, ownership and failure behavior. A reference
feature is a candidate until its fit, rights and required product decisions are
qualified.

When the requested scope includes historical sources, identify the available
branches, tags and revisions relevant to the responsibility. Compare content
and history to find unique or superseded behavior and reuse evidence for
identical content. Record exact source paths and revisions and any access or
coverage limits. Follow the read-only reference policy; routine changes do not
require a new survey of every branch or repository.

The comparison must lead to a usable outcome. Identify which lifecycle behavior
will be reused, adapted or built, and which gaps remain. Reference parity alone
does not establish BTHWANI acceptance. Trace the selected behavior through its
domain owners and affected applications, then verify the integrated journey.

For example, a Store appearance editor may combine Fleetbase's interaction
patterns with a structured section editor and BTHWANI's existing publication
authority. A document canvas, web page editor and native app renderer have
different contracts. Evaluate them separately where relevant. A visual editor
does not own Store permissions or publication, and preview must not publish.
Select specialized alternatives when they better fit the actual targets.

### Local reference locations

On the current Linux development host, `/home/bthwani-dev/bthwani-research-lab`
contains the reference and research collections. `/home/bthwani-dev/bthwani`
remains the sole active product repository. Reference repositories are read-only
research inputs.

| Location | Contents |
| --- | --- |
| `~/bthwani-research-lab/bthwani-workspace` | Historical multi-repository workspace, including its nested Git repositories. |
| `~/bthwani-research-lab/references` | Reference entry point. Its `repositories/upstream`, `archives` and `research` links point to the existing Git references, source archives and qualification collection. |
| `~/bthwani-research-lab/temporary-tests` | Relocated test and qualification workspaces, with a relocation manifest. |
| `~/bthwani-research-lab/git-references` | Git reference checkouts and bare repositories, including Core API, Storefront, Delivery Plus, Enatega and Shopify. |
| `~/bthwani-research-lab/public-source-archives` | Archived upstream snapshots. Check recorded revisions and applicable rights before reuse. |
| `~/bthwani-research-lab/qualification` | Existing qualification evidence and workspaces. |

Other historical backups and recovery directories also reside in the research lab.
Legacy home-directory paths remain as compatibility symlinks. Temporary reference
locations may also exist at `/tmp/bthwani-colors-samrim` and
`/tmp/bthwani-colors-Sambthwani`. The Samrim intelligence reference is at
`docs/reference/intelligence-implementation-reference.md` in that checkout.

The temporary checkouts may disappear or change. If absent, use the upstream
links below and resolve the relevant revision. Local paths are discovery aids
for this host, not required build or runtime inputs. Preserve the existing
collections and verify provenance before reuse. Samrim and Sambthwani remain
ideas-only references under [PRODUCT](PRODUCT.md); their presence grants no
permission to import code or activate AI.

Inspect existing [BTHWANI assets](https://github.com/bthwani3-netizen?tab=repositories) for local capabilities, contracts, tests and provenance. Historical sources such as [bthwani-suite-next](https://github.com/bthwani3-netizen/bthwani-suite-next), [bthwani-suite](https://github.com/bthwani3-netizen/bthwani-suite) and [bthwani-platform-final](https://github.com/bthwani3-netizen/bthwani-platform-final) are read-only reference assets. Resolve the exact repository and revision rather than assuming renamed repositories are equivalent. The [Fleetbase-derived platform source](https://github.com/samriqobth/platform) is a provenance reference.

After inspecting existing assets, examine [Fleetbase upstream](https://github.com/fleetbase/fleetbase) and the corresponding modules for relevant fixes and behavior. Compare actual component revisions. Compare [Shopify](https://shopify.dev/) commerce and merchant experience through official documentation and public engineering sources when useful for the affected responsibility. Compare other qualified specialized alternatives where they improve the decision. Shopify is a learning reference, not a hosted product dependency. Do not import Shopify theme material with incompatible rights or depend on Shopify platform APIs.

Sambthwani, Samrim and historical work tracking contribute ideas, requirements and experience only. Apply the qualification and rights rules in this section to other candidates.

This is a flexible research priority, not an adoption ranking, mandatory sequential gate, exhaustive census or obligation to use a particular stack. Evaluate reuse at the platform, subsystem, domain, capability, component, algorithm/code and knowledge levels as relevant. Prefer the most valuable cohesive unit, not the largest code volume or the smallest extractable fragment. Preserve proven internal contracts, data invariants, tests and lifecycle where beneficial; compare the cost and risk of retaining, adapting, extracting, composing, extending, improving, replacing or independently implementing it. A complete subsystem may be preferable to reconstructing it from disconnected parts. A platform-scale alternative may be studied, but adopting it in place of the selected independent architecture is a material architectural decision requiring evidence and the applicable owner decision under [AGENTS](../AGENTS.md); no automatic inheritance of a reference stack or change to protected reference boundaries. Research independent sources in parallel when useful. Preserve agreed capabilities, compare existing implementations with better alternatives and qualify the best fit (including a new implementation or rejection). Availability, ownership of a fork and repository visibility do not establish operational fitness, copyright ownership or permission to adopt every asset. The new repository remains the sole active product authority.

The following sources are approved for consideration within their listed
responsibilities. The table records research roles and potential value, including
sources beyond Fleetbase. It does not approve a feature, dependency or code
import. A specialized source may provide the best solution for a responsibility,
including when Fleetbase also covers it. Compare only where the source can
change the decision and record the evidence and selection at the owning issue.

Use source code and tests from qualified sources only after the rights and
technical checks below. Shopify is a learning reference without platform API
dependency. Delivery Plus and Enatega guide interaction comparison, and design
guidelines inform accessible presentation. Public descriptions of Vondera,
Elleen and YO Delivery support market and journey research only. Samrim,
Sambthwani and historical work tracking remain ideas-only. The restrictions
apply even when a candidate appears in this table.

| Candidate | Potential value |
| --- | --- |
| [Existing BTHWANI](https://github.com/bthwani3-netizen?tab=repositories) | Primary discovery reference: platform integration, Core API/IAM, Storefront, FleetOps, Ledger, Pallet, existing apps, routing and other assets; qualify per responsibility |
| [Fleetbase upstream](https://github.com/fleetbase/fleetbase) | Compare original components, fixes, improvements and capabilities with the existing portfolio |
| [Samrim — Intelligent platform implementation reference](https://github.com/bthwani3-netizen/samrim/blob/0fae2b0300eb9985a23e04b254f9110962b75fb9/docs/reference/intelligence-implementation-reference.md) | Primary ideas-only reference for Smart by Design, AI Where Needed: embedded intelligence for all four roles, optional Customer/Merchant/Operator assistants, search, matching, recommendations, forecasting, automation, AI-independent core, and cost controls. Reconcile candidate capabilities with current PRODUCT and domain owners; no import of historical code, architecture or governance, and no implied implementation, activation or spending authorization. |
| [Shopify](https://shopify.dev/docs) / [Help](https://help.shopify.com/) / [Engineering](https://shopify.engineering/) / [public repositories](https://github.com/Shopify) | Optional specialized comparison for commerce, catalogue, inventory, orders, Store and Merchant experience and engineering practices. Qualify useful assets without platform integration or a mandatory separate study |
| [Delivery Plus](https://github.com/Delivery-Plus0) | Primary UI/UX comparison candidate: Arabic/RTL Expo journeys, shared screen patterns, typography, navigation and responsive interaction; qualify and adapt assets |
| [Enatega](https://github.com/enatega/food-delivery-multivendor) | Primary UI/UX comparison candidate: commerce, role-specific journeys, motion and feedback; no backend or competing stack adoption |
| [Mercur](https://github.com/mercurjs/mercur) / [Medusa](https://github.com/medusajs/medusa) | Marketplace, catalogue, orders, commerce and administrative experience; assess overlap |
| [Ant Design Pro](https://github.com/ant-design/ant-design-pro) / [Polaris](https://github.com/Shopify/polaris) | Administrative layout, navigation, forms, tables and merchant experience; compare patterns with designated renderer |
| [Apple HIG](https://developer.apple.com/design/human-interface-guidelines/) / [Material Design](https://m3.material.io/) | Native interaction, expressive design, motion, adaptive layout and accessibility guidance; no automatic library adoption |
| [Reanimated](https://github.com/software-mansion/react-native-reanimated) / [Gesture Handler](https://github.com/software-mansion/react-native-gesture-handler) / [Motion](https://github.com/motiondivision/motion) / [Skia](https://github.com/Shopify/react-native-skia) | Specialized motion and graphics examples; qualify actual responsibility, compatibility, rights and performance |
| [Formance Ledger](https://github.com/formancehq/ledger) | Ledger primitives, not all finance |
| [Namma Yatri](https://github.com/nammayatri/nammayatri) | Mobility, matching and fares |
| [Vondera ecosystem](https://www.vondera.app/ecosystem) / [app catalogue](https://www.vondera.app/en/appstore) | Arabic commerce reference for Vondera Store and VShop (store management and marketplace discovery), VPay (payments), VShip (shipping), and [POS](https://www.vondera.app/en/ecosystem/vpos) (in-store sales). VInbox, VFunnel, VMedia, VDomain, VCommunity, Talents and Academy offer additional communication, marketing and merchant support ideas. Compare advertised capabilities against current PRODUCT scope before adoption. Public descriptions only, with no code or asset rights established. |
| [Elleen (إيلين)](https://elleen.app/) / [merchant app](https://play.google.com/store/apps/details?id=com.eleen.merchant) | Yemeni merchant commerce reference for store setup, product and order management, local payments, shipping integrations, staff and reports. Compare [plans](https://elleen.app/pricing) and [terms](https://elleen.app/terms) for advertised capabilities and the merchant's responsibility for an independently managed store. Public descriptions only, with no code or asset rights established. |
| [YO Delivery (VOOO)](https://vooodelivery.com/) / [service guide](https://vooodelivery.com/index-en.html) | Egyptian on-demand delivery reference for Merchant and Captain journeys. Compare branch permissions, delivery requests, vehicle selection, tracking, balance and reporting. [YO SHOP](https://play.google.com/store/apps/details?id=com.linkedGates.VoooManagment) serves shops and branches, [YO Delivery](https://play.google.com/store/apps/details?id=com.vooo.linkedgates.flutter_delivery) serves delivery workers, and [VOOO Menu](https://play.google.com/store/apps/details?id=com.LinkedGates.vooo_menue) describes shop discovery and reviews. Public descriptions only, with no code or asset rights established. No verified ownership link to [VOO / myvoo.app](https://www.myvoo.app/). |
| [ERPNext](https://github.com/frappe/erpnext) | Warehouses, stock, procurement and accounting |
| [Traccar](https://github.com/traccar/traccar) | GPS protocols and tracking |

Search beyond candidates. Learn, Reuse, Adopt, Adapt, Compose, Extend, Improve, Reimplement or Reject by responsibility. Pin exact source revision, inspect code, tests, contracts, migration, resolved dependency evidence and invariants. Analyze source first, resolve needed dependency sources only, run isolated component/runtime verification when needed. Compare actual suitability, direct/transitive licenses, notices, security, performance, maintenance, costs, contracts and recovery before adopting. First exclude candidates that cannot meet applicable non-negotiable rights, security, privacy, data/money integrity, functional, contract and independence/recovery criteria; unresolved evidence is not a pass. Among viable candidates compare lifecycle value and total cost: discovery, adoption or implementation, adaptation, integration and migration, verification, operation, maintenance/upgrades, rework and safe replacement/exit. Include operator/agent effort, actual dependencies, upgrade divergence and the cost of losing existing behavior or test coverage. Use measured or bounded estimates with uncertainty where material; no universal weights, unsupported scores or compensating a mandatory failure with a benefit elsewhere. Establish the admitted responsibility, boundaries, remaining gaps, transition and credible exit path before commitment. Qualify risky assumptions in an isolated representative probe; compare against the simplest viable alternative, including no adoption. Do not build multiple competing implementations merely to complete a comparison. Do not assume rights from a public repo, translation or independent process. AGPL/GPL obligations, product licensing and ambiguous rights require owner review; no outbound product license chosen yet. Record provenance at owning manifest/notice/decision; preserve attribution. For material adoption identify the responsibility and alternatives (including build/reject), exact source/version and rights evidence, affected contracts/data/consumers, security and failure/recovery evidence, maintenance/update or replacement path and acceptance result. Keep necessary evidence at existing owners, not a research-management engine. Label source-only findings; prove actual integration in BTHWANI before acceptance. Never ship unqualified code or data. A component in another language may be better than rewriting it into Go. Do not run competing commerce/ledger systems; ensure adopted sources/artifacts reproduce independent of lab, old checkout and reference private accounts. The three historical projects are ideas only, never asset imports.

## Low-effort user journeys

Keep authoritative facts, eligibility, defaults and recommendations with the owning domain and expose them through typed, authorized contracts. Applications own presentation and transient interaction state. Load relevant read-only context on entry when justified, preserve edits across recoverable failures and refresh stale facts before commitments. Avoid duplicate business rules and speculative automation. Provide a clear manual path when context is absent or uncertain. Keep core journeys functional without AI.

### Search, recommendations and recovery

Catalogue and Store discovery expose authorized published results with Arabic normalization, alternative names and relevance ranking; product identifiers and barcodes retain exact matching. Keep Store Offer and physical stock authoritative across all display sections. Search and basic matching work without a model. Forecasts and budgeted baskets are suggestions with explicit sources and limitations. Revalidate price, availability and permissions before a user confirms. Restore only authorized drafts after account verification. A Store switch clears private cached views and discards late responses for the previous context.

## Intelligence in domain owners

Intelligence in the full stack is mandatory for each admitted journey. Domain
owners must derive applicable signals, eligibility, defaults and suggested next
actions from their own facts and expose evidence and freshness through typed,
authorized contracts. Applications must render contextual actions and preserve
task context without duplicating business rules. Use existing domain events or
bounded reads for timely updates where warranted. Prevent stale suggestions from
becoming commitments by checking current state and permissions at the write owner.

Operator workspaces must bring relevant authorized context and permitted actions
to the affected resource, with direct navigation from prioritized exceptions.
Customer, Merchant and Captain applications must also consume domain-backed
context, defaults and actions in their own task flows across supported targets.
Verify the path from domain facts and contracts through presentation and action
readback in each affected application. Adapt interaction to the role and device,
including safe, low-distraction Captain guidance. Explain
recorded causes and distinguish hypotheses from evidence. Introduce automated
actions only within explicit owner-defined permissions and recoverable contracts.

Implement deterministic validation, matching, ranking, defaults and derived
signals at the domain that owns their facts. Expose them through its typed
contracts to all relevant applications. Keep UI state and presentation in the
apps, and revalidate current facts and permissions before commitments. Prefer
simple rules and measured baselines. Add statistical methods or models only
when they improve the task and satisfy the applicable privacy and cost controls.
Core operation and recovery must work without a model. Search in the catalog
ranks published offers using Arabic normalization and stable tie breaking.
The current public item search matches title, unit and item ID. Owner-scoped
GTIN lookup is a separate operation. Public barcode discovery requires its own
publication and authorization checks. Evaluate bounded database search before
expanding catalogue size; the current handler loads the Store's items before
ranking them.
No shared AI service or duplicate business authority is required.

Core intelligence must have no runtime dependency on a model, provider
credential, model quota or assistant session. Domain rules, authorized reads,
guidance, routine automation and recovery must remain available with providers
unconfigured or unavailable. Keep optional assistance outside the critical
path. A failure of assistance must leave the ordinary task usable. Verify this
boundary through the affected application and owner contracts.

For forecasting or optimization, define the owner, objective, constraints and data provenance. Compare forecasts against a simple baseline on time-separated data, report uncertainty and monitor drift where applicable. A recommendation cannot commit stock, money or rights.

For optional model calls, the owning capability validates the actor, purpose, data scope and current availability before sending data or invoking a provider. Use a reusable conversational integration across Customer, Merchant and Operator when assistance is admitted. Derive actor, active Store and grants server-side, retrieve task-relevant facts through bounded owner contracts, and isolate sessions by actor, role and scope. Share transport and presentation where appropriate without sharing sessions or granting domain authority. Prefer one model when evaluation supports it; model selection and hosting remain separate decisions. See the [coordination specification](COMMUNICATION-INTELLIGENCE-SPEC.ar.md). Tool results and committed outcomes come from the owning domains. Captain task guidance remains independent of conversational models.

Keep the assistant session scoped to the authenticated actor, role and Store across navigation. Expose bounded page context and typed, allowlisted navigation targets through each application’s existing router and feature actions. Use the existing owner operation for writes from either the page or assistant, with current authorization, revision checks, confirmation and idempotent recovery. Never execute model-supplied URLs or UI scripts. Reuse page editors and preserve unsaved work. Clear private view state and discard delayed results on scope changes. The shared integration may present a compact panel or full chat without creating a second session or navigation authority. See the [coordination specification](COMMUNICATION-INTELLIGENCE-SPEC.ar.md).

Reuse qualified media capture, upload and playback components across conversations and assistance where appropriate. Conversation attachments retain owner-scoped authorization on access. Assistant microphone input and spoken replies use purpose-specific permission and explicit stop controls. Continuous duplex voice, background listening and live video are outside the initial scope. Qualify voice quality, latency and cost before enablement.

Commerce decodes and re-encodes conversation images and recorded MP4 before
storage. The video boundary uses a locally provisioned FFmpeg/ffprobe pair
with bounded input, duration, dimensions, processing time and concurrency.
Only sanitized output is stored. Missing processing capacity fails the upload
without changing the conversation. Deployment must provision and security-review
the executable and its system libraries. The product does not bundle the binary.

For an admitted external communication channel, Identity owns verified account linking and consent, and Notifications owns recipient eligibility, delivery attempts and opt-out enforcement for its messages. Domain owners retain authority over the underlying order or other action. Optional persistent assistant context requires an explicit owner, actor and role scope, retention and deletion contract before storage is admitted. Do not reuse another role's session or infer consent from channel availability.

Where paid calls are admitted, use the authorized financial and operational owners to enforce a bounded cost before dispatch. Account for concurrent reservations, outstanding unknown outcomes, price version, currency, period and provider usage. Reject calls with unknown maximum cost or insufficient allowance. Reconcile actual usage and preserve uncertain reservations until resolved. Stopping a capability blocks new calls including retries and background work, while tracking already dispatched calls and committed domain effects. Do not introduce a separate ledger or paid fallback. An unavailable control must fail closed for paid calls while ordinary product functions continue.

### Food preparation notes

Catalogue owns the Merchant's explicit declaration that an offer is food and
may receive a preparation note. It defaults to disabled and binds each change
to the offer identity revision. A changed identity requires a new declaration.
The declaration is not a food safety certification. Public offers expose the
current permission and identity version only when enabled.

Commerce owns the optional per-line text and its reviewed identity version.
Checkout saves the exact reviewed body, then locks the current Catalogue
permission after stock locks and binds an immutable snapshot in the order
transaction. Replays use the original snapshot and cannot add or change text.
The note does not affect price. Only the Customer and authorized Store order
projections include the text. Captain, Operator and public projections omit it.
General delivery notes remain a separate responsibility.

## Decisions and acceptance

Decision authority follows the responsibility. [Product](PRODUCT.md) and the
owner audit govern product requirements, this document governs architecture and
domain boundaries, [Development](DEVELOPMENT.md) governs verification and delivery,
and [Security](../SECURITY.md) governs safeguards. GitHub Issues own current work
and acceptance evidence. Resolve conflicts with the relevant decision owner;
keep proposals distinct from approved decisions and remove competing copies
after preserving unique decisions at their owner.

For a material decision or necessary exception, record the owner, affected
scope, evidence, risks and reversal or review condition at the owning location.
Exceptions cannot bypass security, financial or custody invariants. Platform
policy authority, Store settings and daily operations remain distinct; the
owning domain enforces authorization and rules at the protected operation.

For a material product rule, trace the approved decision to the owning domain,
the protected write or read operation, its contracts and affected consumers.
Keep enforcement with that domain and use its existing revision and audit
mechanisms where required. Preserve the applied decision context when the
domain needs it to explain historical outcomes. Shared views and previews
consume the owner's result and cannot authorize a commitment.

Keep an exception with the decision it qualifies. Reassess it when its
assumptions change and remove it when the need ends. A candidate exception
cannot change an approved product decision or grant new authority without the
applicable owner authorization.

Validate choices through real vertical slices, not tool installation. Use proportionate decision notes for material choices, alternatives, evidence and reversal conditions; no ADR per edit. Specific dependencies, supported versions and boundaries are qualified/pinned in native sources. Distinguish binding requirements, preferred defaults, candidates and verified facts; revisit decisions when requirements, risk, evidence or alternatives change, not for uniformity. Product licensing remains an owner decision, not inferred from reference licenses or repository visibility; never publish or adopt assets with unresolved rights. No required final stack migration before first working slice. Follow PRODUCT and DEVELOPMENT for actual acceptance and authorization.

### Store delivery thresholds

Merchants owns versioned platform permissions for optional Store minimum and
free-delivery thresholds, and the Store owner's scoped threshold settings.
Operator publication and Store writes require current authority and revision
checks. Preserve immutable history and replay the original request identity.
A platform revocation masks the affected setting. Re-enabling permission
requires Store reconfirmation for that setting. Unrelated publications preserve
continuously permitted settings.

Customer checkout reads the public effective conditions and submits the reviewed
Store and platform versions. Commerce locks and revalidates both versions after
discounts, before committing an order. It captures the qualifying amount and
threshold eligibility as immutable order evidence. A failed check rolls back
stock and promotion effects. Replays retain the original evidence.

Geography owns the service-area base fee and its revision. Checkout discloses
the configured amount and captures the observed base fee under an area lock.
A positive fee blocks new delivery orders until an authorized funding and
settlement path exists. Unconfigured areas retain their current zero-charge
behavior with an explicit disclosure. Committed orders replay their original
evidence. Pickup remains available.

Finance owns synthetic threshold-exemption funding proposals, Store-owner
consent and Operator activation. A consenting owner cannot activate the same
agreement as Operator. The immutable version records the named sponsor and
scope. Activation records agreement evidence only. Checkout pricing and ledger
postings remain disabled until the corresponding settlement and refund paths
are integrated. The agreement does not authorize real funds.

Threshold settings alone do not authorize a delivery charge or a sponsor.
Commerce must obtain current Geography service-area fees, eligible Promotions
discounts and an authorized Finance funding agreement before quoting and
capturing delivery economics. Revalidate currency and policy versions at
commitment. A stored threshold with no effective value requires review before
a quote can change the customer's fee. Preserve captured terms on adjustments.

### Published business contact

Merchants owns versioned, explicitly published business phone and WhatsApp
numbers and the contact-only profile setting. Private identity contacts are
never used as a fallback. Publication and marketplace consent remain separate.
Commerce checks the contact-only setting under a shared transaction lock for
new orders; contact changes take the exclusive lock. Existing order replays
retain their original result. Customer reads only the published projection and
uses existing BTHWANI inquiry capabilities alongside optional contact links.

### Store preparation estimates

Merchants owns versioned informational preparation estimates. Store owners
and explicitly granted managers may maintain them. Commerce captures the
current version for each new Store Order under the same lock as estimate
changes. Historical orders retain their captured estimate. Customer and Store
order reads use existing order permissions. The estimate carries no automatic
acceptance, arrival promise or payment authority.

### Store order intake suspension

Merchants owns the platform's per-Store order intake decisions. An active
Operator records a reason and version when suspending or restoring intake.
Commerce serializes new order admission with these decisions and preserves
existing orders and their normal authorization. Public availability reflects
the suspension while the Store's own settings remain independent. Publication,
account admission and financial records remain unchanged. Safety holds and
Support escalation require separate controls.

### Store delivery tracking links

Commerce owns the purchaser's versioned creation, replacement and revocation
of a Store delivery status link. Fulfillment supplies the current delivery
stage. The public projection contains only that stage and the link expiry.
It excludes location, addresses, proof, account and financial data. A safety
hold suppresses public access.

The client generates a random bearer token and shares it in a URL fragment.
The API accepts it in a request body and stores only its SHA-256 fingerprint.
Commerce retains fingerprints to prevent reuse after replacement or revocation.
Links expire after one hour. Order locks serialize changes with public reads,
and a version check protects concurrent changes. Retrying the same creation or
revocation returns its recorded state while the matching version remains current.

### Store lot expiry notifications

Inventory owns lot balances and expiry dates. Notifications owns the authorized Merchant's per-Store opt-in window and per-lot read receipts. The in-app notification list derives current positive balances from Inventory using the same Asia/Aden date as stock expiry. Expired balances remain visible until resolved. Preferences use revision checks and access is rechecked on every read and write. Notifications never create a purchase order or change stock.

### Confirmed unsafe lots

Inventory records a permanent, authorized sale stop by Store stock root and lot
code. The stop preserves physical balances, receipts and historical orders.
Indexed bundle input relationships carry the stop to traceable assembled lots.
Untracked stock remains unassigned to a lot. Saleable quantity and allocation
exclude stopped lots, including when they are also expired. Physical transfers
retain their lot identities. The stop locks Store stock roots in the same order
as assembly and checkout and advances affected Offer revisions. Order acceptance,
pickup and consumption recheck held lots under stock locks. Goods already in
Captain custody require the existing safety hold and custody-return process
before cancellation. Authorized customer contact remains with Communications.

### Store CSV exports

Merchant catalogue and order exports use authorized Store reads and explicit
column allowlists. Order export reads all pages in descending order, rechecks
Store access before sharing and splits output into bounded files. Customer
contact details and delivery addresses are excluded from the export projection.
Pages are read sequentially, so changes during preparation can appear in later
pages. Reprepare to obtain current data. Spreadsheet formula prefixes and
control characters are rejected by the shared CSV validation.

### Store stock advice

Inventory owns read-only stock advice. Evidence counts saleable stock once per
root across active locations and confirmed in-transit quantities for enabled
branches. Received, returned, lost, expired and stopped quantities are excluded
from transit evidence. The Merchant reviews observed consumption and complete
history days, capped at 28, and enters lead and coverage days. Advice rounds
demand up and subtracts saleable stock and confirmed transfers, with a floor
of zero. It never creates or prefills a purchase order. Unit changes reset the
observation period.

### Public product comparison

Catalogue exposes a read-only comparison projection for a currently eligible
Store Offer. It uses the same public eligibility sources as discovery and
returns the current price, sale unit and canonical variant attributes. Measured
Offers retain their measurement basis. Stock quantities and private inventory
fields are excluded. Marketplace selection holds up to three Offer identities
and refreshes the projection before displaying their comparison. Comparison
does not reserve stock or change a basket.

### Bilingual product content

The catalogue product owns its primary title, optional English name and Arabic
and English descriptions. Store pages retain their own content and publishing
history. Product proposals retain submitted text for review. Linking preserves
the selected canonical product. Private product edits require access to the
owning Store and shared edits require an active Operator. Edits check the
product revision, advance dependent Offer revisions and record the new text.
Publication snapshots include product identity, revision, text, variants and
images. A changed snapshot requires fresh consent. Public Offer projections
expose text only through current eligible Offers. Search includes the English
name alongside the primary title and retains the original title ranking.
