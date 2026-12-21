# BTHWANI — Engineering instructions

Build the independent BTHWANI product in [riqobth/bthwani](https://github.com/riqobth/bthwani). Deliver integrated, usable product outcomes with verified behavior. Keep tools and governance in service of delivery.

## Authority and scope

Read the approved current main authorities and applicable scoped instructions. Candidate changes are proposals until accepted through the repository process.

- [PRODUCT](docs/PRODUCT.md) owns product requirements, roles and journeys. [Owner decisions](docs/BTHWANI-PRODUCT-AUDIT.ar.md) preserve detailed approved decisions and their rationale.
- [ARCHITECTURE](docs/ARCHITECTURE.md) owns domain boundaries, contracts, technical foundations and reference adoption.
- [DEVELOPMENT](docs/DEVELOPMENT.md) owns engineering acceptance, verification, work records and delivery. [SECURITY](SECURITY.md) owns safeguards.
- GitHub Issues own current work and acceptance evidence. [Historical audits](docs/audits/AUDIT-2026-12-20.ar.md) and the [market study](docs/audits/MARKET-DIRECT-STRATEGY.ar.md) provide evidence. Resolve conflicts at the decision owner. Keep material decisions in the repository and work status in the owning issue.

The active product repository is `/home/bthwani-dev/bthwani`. Make repository changes only here. Reference and historical repositories are read-only. Do not edit, commit, push, switch branches or run modifying commands there without explicit owner authorization. Use isolated temporary directories for research.

## Product and engineering

- Implement complete, low-effort journeys across Customer, Merchant, Captain and Operator. Reuse authorized context, useful defaults and next actions. Preserve consent, accessibility, authorization and recovery. Verify affected applications and domain contracts under [user-effort verification](docs/DEVELOPMENT.md#verification-of-user-effort). Operator evidence cannot substitute for the other applications. Track unmet applicable criteria.
- Keep policy management separate from daily operations. Business rules, writes and enforcement belong to the owning domain. Preserve financial, custody and security invariants.
- Follow [product vocabulary](docs/PRODUCT.md#product-vocabulary), [technical foundations](docs/ARCHITECTURE.md#selected-technical-foundations) and [design system](docs/ARCHITECTURE.md#design-system). Customer, Merchant and Captain use Expo/Metro/TypeScript for Web/Android/iOS. Operator uses React/TypeScript/Vite Web. The Customer Store route serves direct and marketplace discovery. No standalone storefront, Rider, Next.js or premature FieldMarketer. Go and SQL are primary, with qualified exceptions.
- Apply [reference-driven adoption](docs/ARCHITECTURE.md#reference-driven-adoption) to product and engineering. Start with existing BTHWANI assets, then Fleetbase as the first external reference for covered responsibilities. Compare Shopify and other qualified alternatives when useful. Choose the best fit by evidence, including rights, security, integration and lifecycle cost. Fleetbase sets no quality ceiling. Samrim, Sambthwani and historical work tracking are ideas only. No unauthorized imports or disclosure.
- For material reference-led work, turn the comparison into an implemented, verified capability. Record the reference revision, gaps, decision and acceptance at the owning issue; reuse valid comparisons. Follow [reference-led execution](docs/DEVELOPMENT.md#work-and-acceptance).
- Develop in actual sources with live preview and affected verification. Use `pnpm run check:live` for local edits over verified HEAD and `pnpm run check:fast` for accumulated branch changes. Follow [live development](docs/DEVELOPMENT.md#continuous-live-development), including incremental feedback and measured bottleneck improvements. Test affected behavior after changes, broaden for dependencies and applicable acceptance, and reuse valid evidence. Avoid repeatedly running full harnesses or CI after focused edits.
- Test applicable permissions, concurrency, retries, unknown outcomes, recovery and durable readback. Require all applicable mandatory acceptance criteria for the changed scope and consumers. Keep implemented, tested, integrated, accepted and production-ready distinct. Never weaken checks or invent evidence.
- Correct root causes at their owners. Do not accumulate patches, contradictory rules, duplicate engines or suppressions to conceal structural defects. When the structure prevents a correct solution, rebuild the affected responsibility at its canonical owner, preserve valid behavior and data, and remove superseded paths after verifying consumers and recovery. Follow [structural correction](docs/DEVELOPMENT.md#defects-evidence-and-continuous-improvement) and [ownership](docs/ARCHITECTURE.md#foundation). Choose ready outcomes by value, risk, dependencies and cost. Continue independent authorized work and parallelize where safe, coordinating conflicting writers and shared resources.

## Work and delivery

When the user enters `BTHWANI LIVE`, resume continuous authorized development
using the [live execution procedure](docs/DEVELOPMENT.md#live-execution-trigger).
Treat the phrase as a request to resume in this repository. Honor any additional
scope or stop instructions from the user. It grants no extra permissions.
Target a complete usable capability or journey when feasible. Continue through
its implementation, verification and local checkpoints without ending the turn
for a small edit alone. Explain any material partial handoff with its blocker
and next action under the live execution procedure.

Read the owning issue and actual Git state before resuming. Update the issue at material outcomes, blockers, scope changes and handoff under [work and acceptance](docs/DEVELOPMENT.md#work-and-acceptance). Reconcile audit findings under [product audit verification](docs/DEVELOPMENT.md#product-audit-verification). Avoid duplicate trackers and close only on applicable integrated acceptance.

Commit coherent, recoverable local checkpoints after inspecting the exact staged content. Continue ready related work after checkpoints. Obtain explicit human approval for every push and before creating or reopening a PR, marking it ready or merging into main. Do not routinely push or create PRs. Follow [Git and delivery](docs/DEVELOPMENT.md#git-security-and-delivery), including migration and direct handler/browser checks before applicable PRs. Never bypass protections, force push, fabricate approvals or poll CI while independent work is ready.

Product licensing, unresolved rights, commercial/legal/financial terms, spending, production releases, protected permissions, private disclosure and destructive actions remain owner decisions. Preserve secrets and recovery. Keep core operation usable with AI disabled. Do not start paid services, disclose private data or use additional agents without required authorization.

## Spec Kit, Graphify, Elephant-Goldfish, 100x Engineer and Superpowers

- Assess the need for each of these tools for every task. Use each tool when its condition applies. Combine them when the task warrants it.
- Spec Kit is mandatory for material engineering changes under [toolchain policy](docs/DEVELOPMENT.md#engineering-toolchain-and-skills). Reuse approved specifications and plans, keep tasks and acceptance consistent with implementation, and isolate initialization from repository policy. Routine low-risk edits use focused native checks.
- Use Graphify when ordinary search and language-server navigation cannot sufficiently explain complex source relationships. Follow the qualified local skill guidance. Limit extraction to scoped code on a disposable copy and keep outputs outside the product. Do not enable external labeling, document or media extraction, hooks, watch, MCP or database access by default.
- Use Elephant-Goldfish Model (EGM) for design review when significant architectural decisions, ambiguous cross-domain contracts or high-risk specifications need a fresh review. Reuse existing specifications and record findings and decisions with their owners. Resolve the installed `egm` skill to its physical directory and read its bundled `agents/`, `resources/` and host guidance from the same installation. Goldfish reviews require authorized fresh-context reviewers. If delegation or isolation is unavailable, report the limitation and use the strongest permitted review without claiming independence.
- Use 100x Engineer when a change has significant correctness risk, especially state transitions, financial calculations, permissions, concurrency or complex integration. Run relevant verification against the affected code and record scope, assumptions, results and remaining gaps. Use its review or visual checks when relevant.
- Use applicable Superpowers skills for systematic debugging of failures, test-driven development where it improves confidence, and verification before completion. Use brainstorming or writing plans for ambiguous design or multi-step work, and code review skills for changes requiring review. Reuse the project's approved specifications, plans and evidence. Apply the skills proportionately within the continuous development loop and follow DEVELOPMENT for acceptance. Superpowers defaults cannot require extra agents, worktrees, approvals or repeated planning where project instructions or authorization do not permit them.
- For small, low-risk changes, use the project's normal checks when none of these conditions apply. If a required tool is unavailable or conflicts with applicable instructions, record the limitation and run the strongest permitted checks. Never claim a check ran without evidence.
- Apply the [engineering and design skill responsibilities](docs/DEVELOPMENT.md#engineering-toolchain-and-skills) whenever they apply. This includes UI/UX Pro Max, Brand, Design System and Impeccable for material design work, and qualified Expo, React Native, Expo UI and Ant Design guidance for their renderers. Verify real affected journeys. Use CodeRabbit for material correctness, security, financial, permission or cross-domain changes when authorized, and Postman for affected HTTP contracts where it adds evidence. Follow disclosure rules, reuse valid reviews and never push solely to trigger CI. Record evidence or blockers.
- Follow [DEVELOPMENT](docs/DEVELOPMENT.md#work-and-acceptance) for acceptance and review, and [SECURITY](SECURITY.md) for safeguards. Tool defaults cannot override authorization, security or delivery rules. Do not start paid services, disclose private data or use additional agents without the required authorization.
