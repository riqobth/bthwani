# BTHWANI — Development and delivery

## Workspace and research

Edit, verify and preview the actual sources of riqobth/bthwani directly. This is independent of editor, agent and tool choice. Prefer local execution and use qualified cloud resources when they improve the outcome. Isolate test data, processes or build outputs as needed. Research must not become a required build/runtime input. Preserve historical work, dirty state, runtime and backups. Follow [AGENTS](../AGENTS.md) and [reference-driven adoption](ARCHITECTURE.md#reference-driven-adoption); inspect exact relevant references, reuse authorized local assets, fetch only what is needed. Record relevant provenance and distinguish static analysis from runtime results. Use synthetic fixtures and separate credentials; no privileged mounts, untrusted setup, unauthorized remote or paid work. For affected responsibilities, record the existing BTHWANI evidence, the relevant Fleetbase upstream comparison, and the reason for adopting, adapting or rejecting the candidate. Consider specialized alternatives when needed; reuse valid evidence and verify the selected behavior in the actual product. No mandatory portfolio audit before an independent ready slice.

Research by decision impact, adopt by cohesive lifecycle value, and choose coherent outcomes and integration scope for the best overall result. Reuse valid evidence and stop comparison once sufficient for a decision; test the smallest material uncertainty. Do not wait for full-stack qualification or recreate proven components merely to complete a comparison.

Verify completeness in both directions during material capability work. Trace
approved requirements to implemented behavior and integrated acceptance, with
unmet requirements and deferrals visible at the owning issue. Review relevant
reference capabilities for omissions and record whether each material candidate
is already covered, required, proposed for approval, deferred or rejected and
why. Reuse valid evidence and assess the affected responsibility without requiring
an exhaustive portfolio audit. A reference feature does not become approved
scope through comparison alone.

For material reference-led work, record a compact decision in the existing
owning issue. Identify the user outcome, present product behavior, exact reference
revision and relevant paths, meaningful differences, alternatives and the reason
for the selected approach. State rights or integration uncertainties and the
next usable result. Follow the selected unit through affected contracts, data,
applications and recovery. Use focused checks while developing and verify the
integrated result against applicable acceptance. Reuse valid evidence when the
source and assumptions remain valid. A coherent result may use several safe
checkpoints; do not impose a single commit or a full portfolio review.

Before material implementation in a covered responsibility, establish the
reference-to-product decision above. Map each material gap to reuse, adaptation
or implementation and an observable acceptance check. Reuse a prior decision
when its revision, scope and assumptions still apply. A comparison, copied
module or passing isolated test cannot close the capability. Verify the usable
end-to-end behavior and record remaining gaps or blockers at the owning issue.
Continue through related implementation steps while the approved outcome is
ready. Do not require a new comparison for each edit.

For each material capability, carry the selected reference behavior through
its owning contracts, data, applications and recovery as applicable. Do not
declare completion from a reference report, isolated fix or passing unit test.
If a required gap remains, keep the capability open and continue ready work or
record the specific blocker. Verify the applicable integrated acceptance
before closing the owning issue.

For material capability acceptance, the owning issue must link evidence for the
selected reference decision, the implemented behavior and the affected consumer
journey at the tested revision. Record what was reused, adapted, built or
rejected and why. Where structural defects were found, link the correction and
the verification of the replacement and retired paths. Verify relevant failure
and recovery cases as well as the successful path. Missing, stale or failing
mandatory evidence blocks acceptance. A report, code diff, green isolated test
or status label cannot substitute for integrated behavior. Reuse valid evidence
and record non-applicability with a reason. Do not require this material-work
record for routine edits already covered by the existing evidence.

When a comprehensive audit is requested, record its agreed scope and coverage
in the owning work item. Identify reviewed capabilities and source revisions,
unique target-only behavior, excluded or deferred candidates with reasons, and
inaccessible or unverified parts. Distinguish source inspection from executed
checks and integrated acceptance. Link each material confirmed gap to the
selected decision, implementation and affected consumer evidence, or record
the blocker and next action. Reuse valid evidence and continue ready work while
other parts remain under review. An audit inventory does not establish acceptance
or require a separate backlog.

Reverse-engineering audits use the [canonical reverse-analysis governance](REVERSE-ENGINEERING-GOVERNANCE.ar.md)
for safe inspection, dynamic and static evidence, coverage and limits. Carry
confirmed useful findings through the owning issue into an implemented,
integrated and verified BTHWANI capability.

## Delegation and coordination

Use subagents only when necessary to complete work safely or obtain a mandatory
independent review, and only when the host and its instructions permit it.
The main agent handles ordinary work. Speed or convenience alone does not
justify delegation. Use the minimum number of subagents needed and record why
delegation was necessary. This scoped authorization needs no repeated owner
approval when it applies.

Give each subagent a clear outcome, permitted files or read-only scope,
constraints and evidence to return. Assign one writer per conflicting scope.
Coordinate shared contracts before parallel edits. The main agent controls Git
state, integrates results, resolves conflicts and verifies the complete outcome.
Reuse valid findings and test evidence. Avoid duplicate investigations, checks
and competing edits. Stop or redirect work that no longer adds value.

Independent review requires a fresh context without the implementer's reasoning
or conclusions. Record the reviewed revision, findings and limitations. When the
host cannot provide authorized isolation, perform the strongest permitted
review and leave any unmet mandatory independent review open. Subagents do not
receive authority to push, create or merge pull requests, spend, disclose private
data, modify reference repositories or delete protected data. Assigned local
development work may reset disposable synthetic data. Existing
owner decisions and host restrictions remain in force.

## Local development

The [local synthetic data policy](LOCAL-DEVELOPMENT-demo-DATA.md) owns market initialization, scenario replay and reset behavior. Feature work includes preparing and verifying affected scenarios when needed under [development alongside product changes](LOCAL-DEVELOPMENT-demo-DATA.md#development-alongside-product-changes).

### Local performance checks

With the synthetic payment simulator running, use
`pnpm run check:performance:local` for the bounded k6 health smoke test.
It targets loopback only, disables usage reporting and redirects, and fails on
unsuccessful responses. This checks simulator availability under a small
concurrent load. It does not establish checkout latency or production capacity.
Add journey-specific scenarios and latency thresholds only when the owning
domain has representative synthetic fixtures and agreed performance objectives.
Do not run load tests against shared or production environments without authorization.

The locally installed `govulncheck` is available for authorized Go dependency
verification. Its default database is external. Qualify the execution environment
and data handling before use. Installation alone does not establish a passing
security check or CI coverage.

Local live development uses synthetic users, cities, hours, prices, subscription and funding terms, and simulated payments and settlements. Choose and change these values freely. Implement and test the complete journeys. Make values that change during normal operation configurable by the authorized actor. Selecting a store or pickup city needs no separate owner decision.

All local development and test data are disposable. Delete, replace or regenerate them as needed without requesting owner approval. See [development and test data](#development-and-test-data) for database resets and migration rebuilds.

Local accounts use `@example.invalid` addresses. Identity, mail and the
database run on a private Docker network. A fixed bridge exposes the database
and identity on loopback for local tools. Recovery mail stays in the local
sink. Local app previews use synthetic positions and keep sharing inside the
app. In-app notifications remain available. No external push provider is
started. Payment fixtures are retained across simulator restarts and removed
by a profile reset.

API binaries, build records and Air logs live in the selected profile's local
state directory. A profile reset removes those artifacts with its other state.

## Work and acceptance

This section is the canonical repository owner of engineering acceptance and review policy. AGENTS and SECURITY refer here; security-specific safeguards remain owned by SECURITY. Keep project-specific rules and material decisions at their actual repository or GitHub work-record owners rather than in private tool instructions, chats or duplicate policy documents. Use approved main authorities until a candidate policy is duly accepted. A change of development interface does not require requalification of the product or toolset absent an actual affected requirement.

Select ready outcomes by value, risk and dependencies; implement and verify directly in product branches. Inspect affected sources, consumers and permissions; coordinate shared writers. Maximize useful safe parallelism: run independent discovery, edits, builds, tests and remote checks concurrently when capacity and actual dependencies permit. Serialize conflicting writes, schema/generator operations and Git state changes; avoid oversubscription and repeated polling. Reuse existing Issues/Projects/PRs without a required one-to-one mapping between tasks and delivery units. Record material blockers, evidence and next action when useful, preserve recoverable work before it is at risk, continue independent work and close only on applicable integrated acceptance. When an outcome is complete or blocked, reassess ready work against current dependencies, value and risk. Combine related changes where this improves the usable outcome. Prefer reversible coherent increments without deferring cross-cutting invariants.

GitHub Issues are the shared task and handoff record. Use the existing [BTHWANI Engineering project](https://github.com/orgs/riqobth/projects/1) as an optional view when useful. Its existing statuses and priorities can help coordinate work without duplicating issue content. Coordinate active writers on the same scope; a status or comment is not a lock. Use native issue relationships for genuine dependencies and sub-issues only for independently verifiable parts. A blocked item records its blocker and is reassessed when it changes.

Apply structural review to every issue, from the first source inspection through
acceptance. Trace the affected responsibility, data, contracts, generated outputs,
consumers and checks. Expand the review when evidence reveals shared defects.
Scale the depth to the actual impact. Correct proven structural defects at
their owners before adding dependent behavior, remove superseded paths after
verification, and apply the [development data policy](#development-and-test-data)
to authorized resets. Record material findings and remaining acceptance in the
owning issue. Closing requires evidence for the affected integrated behavior.

For material governance changes, trace the approved decision through its
responsible domain, contracts and affected consumers. Verify the permitted
operation and applicable denial, revocation and stale-revision cases at the
owning operation. Check historical readback and recovery where the domain
requires them. Link the tested revision and evidence in the owning issue;
record unverified cases and their reasons. Reuse existing checks where they
cover the rule, and add a regression check when a proven gap warrants it.
Use the [work issue template](../.github/ISSUE_TEMPLATE/work.md) for new issues.
When starting an existing issue, add the structural review checklist if absent.
Record evidence and reasons for non-applicable items in the issue. The template
links to this policy and does not establish acceptance by itself.

For each coherent outcome in an issue, identify the owning issue, confirm its scope and current state, and inspect actual Git state. Record one concise gate line before dependent work and reuse it across related steps. For material outcomes, explicitly list Ponytail, 100x Engineer, Superpowers, Spec Kit, Graphify, and EGM with status `used`, `N/A(reason)`, or `blocked(fallback)`. Include scope/acceptance and focused results. Reassess when scope or risk changes and update the same line with acceptance evidence. Routine outcomes list their focused check and why the routine criteria hold. Material blockers, scope changes, and handoffs still require concise updates. If GitHub is unavailable, keep the line in an authorized local work record and link it later.

Each progress comment records the outcome, branch and commit when available, relevant verification results and limitations, remaining blockers and the next action. Update the existing issue fields when scope or acceptance changes. Close only after applicable integrated acceptance and review. When GitHub is unavailable, record the same information in an authorized local work record and link it to the issue at the next available opportunity. Continue independent authorized local work. Never publish secrets or protected details to satisfy an update.

Keep outcome, scope/owner, acceptance, actual dependencies/blockers and evidence in the issue; link execution and review rather than copying their contents. When handing off, leave one concise issue comment with what changed, the branch or commit, test results and limitations, blockers and the next action. On resume, read the issue and check the actual Git state before continuing. If GitHub is unavailable, continue authorized local work and record the handoff in an authorized local work record until it can be linked safely. On start/resume, recover current authority, actual source and relevant state; reuse valid evidence and recheck only changed or uncertain conditions. Preserve material decisions at their owners and a concise recoverable checkpoint when needed for continuity or recovery, without repeated status records. Mark historical snapshots as historical; do not treat chat memory, old headings or a previous report as current state. Keep private environment and recovery details in authorized local state, not public Git. Use native fields and automation where sufficient, without a custom scheduler, scoring engine or duplicate status fields. Do not use automatic closure or Done as proof of acceptance: only close a completed issue after applicable integrated evidence and reviews; use non-closing references if a merge alone would not satisfy acceptance. Reconcile board state against issue/PR and evidence; reopen when acceptance is invalidated, and distinguish canceled/duplicate work from accepted outcomes. Do not publish protected security details or secrets in issues, project items or logs. Add fields, views or automation only to solve a demonstrated need; do not make project availability a prerequisite to authorized local work.

For a material slice define scope, owner, expected behavior, contract/data effects, acceptance, dependencies and review needs before implementation. Verify fastest sufficient checks during development: Go unit/race/fuzz, real SQL integration, API contract and consumer tests, TypeScript/lint, Playwright Web and native device tests (Maestro where qualified). Test deny/tenant boundaries, concurrency, retries, idempotency, unknown results, failures, rollback/restore, real readback and user journeys as applicable. Testcontainers, Postman/Schemathesis and security tooling only when useful. Mocks cannot certify actual integration. Record exact candidate and commands/results in owning checks and work record. Missing/skipped/stale mandatory evidence blocks acceptance, not just failure. Review material changes critically against intended behavior and risk. For material changes, including trust boundaries, authorization, money and protected data, require critical engineering review of the exact candidate against intended behavior and invariants, with sufficient complementary verification of affected consumers, negative cases, concurrency, failure and recovery as applicable. Use qualified analysis and review tools where they add evidence; resolve material findings and record limitations. Review and green checks alone do not establish acceptance. Keep development acceptance, integration, commercial decisions, activation and production release distinct. Preserve all actual repository protections, applicable external or legal review obligations, protected owner decisions and operational separation of duties. If an independently imposed review or other mandatory gate applies, satisfy it before the affected integration; never fabricate approval, bypass protections, or waive unresolved mandatory evidence. Record actual blockers once at their owner and continue independent authorized work.

Require 100% of mandatory criteria applicable to the current change, including affected consumers, dependencies and regressions. Define applicability from impact before evaluating results. Never narrow scope to excuse a failure. Integrate coherent, valuable outcomes autonomously when appropriate; eligible individual increments may remain together for efficient integration. Do not delay necessary integration or preservation for unrelated work. Verify the merged result before closing the corresponding outcome. Track wider journey, product and release readiness separately.

For SonarQube and other analyzers, check the rule against the actual revision, inputs, execution path and risk. Fix real defects at their source with the simplest sufficient change and regression evidence. Record non-applicability or a false positive on the individual finding with supporting evidence and recheck when assumptions change. Keep unresolved risks explicit. Preserve rules, thresholds, coverage and required checks. Missing analysis cannot establish a pass. Block only the affected scope when a mandatory gate is unmet.

Development Ready: reproducible build/run/test/restore; Product Ready: admitted real Web journeys, backend/concurrency/permissions/recovery evidence and mandatory security checks (Android/iOS native device verification is not required to close issues); Production Ready: additional approved release/operational/legal evidence. No claim based on health, screenshot, generated code or green partial CI.

Apply verification effort by actual change impact and reversibility, not a fixed ceremony: local routine changes need focused checks; cross-domain, contract, persistent data, security and financial changes need affected-consumer, negative, concurrency and failure/recovery evidence and applicable review. Derive assertions from intended behavior and invariants, not merely observed implementation; prove significant checks can reject representative wrong behavior. Keep cheap feedback frequent, broaden verification when evidence is uncertain or impact grows, and never omit an applicable mandatory check for speed. Stop the affected integration if mandatory evidence fails or is missing; continue genuinely independent authorized work. Reuse the existing evidence model rather than creating a separate checklist authority.

Run the Go race detector on affected packages during backend development. Run the full backend race suite for backend release verification and high-risk Go changes, including changes to shared state, concurrency, financial operations or cross-domain behavior. Include affected callers when the change crosses package boundaries. The full backend CI check remains required.

On Linux, race detection requires a C compiler and `CGO_ENABLED=1`. From the repository root, use `CGO_ENABLED=1 go -C backend test -mod=readonly -race ./...` for the full suite, or replace `./...` with the affected package paths for focused checks. Add `-count=1` when a fresh test execution is needed. Record unavailable or failed mandatory checks as gaps. Race detection covers only executed paths, so retain applicable concurrency and integration tests.

For governance audits, compare the approved main authorities with the exact
candidate and identify which findings depend on unmerged changes. Trace each
material claim through the role, contract, owning code and SQL, failure and
readback paths. Record source inspection separately from executed evidence.
Historical migration fixtures must run against their matching schema version.
Use Spec Kit for material engineering changes in a temporary workspace. Record proportionate requirements, plan, tasks and consistency review. Preserve durable decisions and evidence at their owners, then remove working files. Routine edits use focused checks.
Record decisions at their existing owners and link evidence from the issue.
A passing isolated migration run does not establish browser, device or release
acceptance.

For intelligence-related work, use the [intelligence reference](https://github.com/bthwani3-netizen/samrim/blob/0fae2b0300eb9985a23e04b254f9110962b75fb9/docs/reference/intelligence-implementation-reference.md) as research input. Verify affected owner contracts, role isolation, failure recovery and operation without AI under the acceptance policy above. Evaluate provider quality and cost only when relevant and authorized. Historical acceptance examples do not establish current evidence.

For platform-policy changes, verify the effective rule at its domain owner, authorized and denied changes, local Store constraints, and an ordinary staff journey that remains in its existing workspace. Verify that Policy Center readbacks link to the same domain editors with scope preserved and clear stale or denied data. Verify historical commitments, concurrent changes and recovery where applicable. Check affected application readbacks and avoid duplicate write paths. Use existing domain evidence and proportionate checks without imposing a separate approval cycle on routine settings.

For changes to settings or rules, apply [platform policy ownership](ARCHITECTURE.md#platform-policy-ownership) when scoping the issue. Record the kind of change, its responsible domain, scope, write authority and affected enforcement points. For shared rules, identify the owner and the affected domains. Trace existing editors and consumers before adding another path. Verify the applicable permissions, current and historical behavior, and recovery at the owners. Record missing evidence in the owning issue. Routine data updates need only the checks appropriate to their domain.

For interactive previews and simulations, verify the affected real consumer with draft and published values, reset and authorization boundaries. Where calculations are involved, compare with the owning domain on equivalent inputs and revalidate at commitment. Prove the absence of unintended writes, payments, reservations, notifications and external calls for the affected paths. Test concurrent changes and unknown outcomes where applicable. Distinguish synthetic or estimated results from verified decisions. Use focused evidence for routine settings and broaden checks according to impact.

For stateful financial journeys, verify collection, any required handover and beneficiary posting separately using eligible captured terms. Test platform Captain cash retention and wallet replenishment without physical handover, and qualify other collector models independently. Test replay, conflicting intent and durable role-specific readback. A fixture that omits terms cannot establish whether settlement works with valid terms. Run historical SQL fixtures at their matching schema versions and current fixtures at the current version.

### Decision quality and market evidence

For material work, record the user problem, expected benefit, responsible
domain, relevant alternatives, risks and observable acceptance in the owning
issue before implementation. Reuse valid product decisions and reference
comparisons. Scale the review to impact. Routine changes need focused checks
and do not require a new market study. Apply the existing security, financial,
structural and [user-effort](#verification-of-user-effort) requirements.

Trace consequential journeys through success, denial, stale data, concurrency,
unknown outcomes and recovery as applicable. Verify the real affected
consumers and durable results. Investigate contradictory rules, redundant
steps, stale responses and checks that accept wrong behavior. Correct proven
root causes at their owners and retain evidence of the replacement. Missing
applicable mandatory evidence blocks acceptance of the affected scope.

For material competitive or commercial claims, record the compared journey,
source, date, baseline, measurement method and limitations. For market
experiments, record the hypothesis, segment, metrics and denominators, guardrails,
authorized budget and duration, and decision criteria under
[product direction](PRODUCT.md#competitive-outcomes-and-market-validation).
Use scoped, privacy-preserving evidence. Separate observed results from
assumptions and incremental effects from associations. Record the decision to
continue, adjust, stop or expand and its owner. If evidence is inconclusive,
state what remains unknown. Do not authorize spending or release through an
engineering acceptance result.

Reuse the owning issue and existing domain analytics. Track implementation,
verified behavior, integrated acceptance and field evidence separately.
Field evidence is required for claims or expansion decisions that depend on it.
It does not block independent synthetic development or routine engineering
acceptance. Reassess priorities by user impact, risk, dependencies and measured
value, including operating costs when relevant.

### Product audit verification

When resuming audit work, reconcile each affected finding against current
source, valid evidence and its existing GitHub issue. Record the owning domain,
remaining behavior, dependencies, acceptance evidence and next action in that
issue. Mark historical findings resolved, superseded, deferred or awaiting an
owner decision only with the reason and supporting reference. Keep unique historical evidence and provenance in the [reference inventory](audits/REFERENCE-INVENTORY.ar.md) or the owning issue. Remove superseded reports once their relevant content has been preserved. Do not create duplicate tasks for the same
outcome or infer acceptance from a checklist or historical test result.
Close only after the applicable integrated evidence and review requirements
in [Work and acceptance](#work-and-acceptance) are met. Record protected decisions
separately from engineering work that can proceed independently.

Keep a short current outcome summary at the owning issue when historical notes
obscure the remaining work. Identify the relevant audit section, current source
and evidence revision, already implemented scope, remaining acceptance checks,
real blockers and the next ready action. Distinguish source inspection and
checked specification tasks from executed tests and integrated acceptance.
Update the summary when evidence changes. Preserve unique historical evidence
and use existing domain issues for shared responsibilities. Rename misleading
issue titles when their approved scope changes. Do not duplicate the audit as a
second backlog or require a full audit for each change.

For a full reconciliation, trace numbered findings and material unnumbered
owner decisions to the existing domain issues and applicable specification
tasks. Record uncovered behavior, superseded scope and deferred decisions.
Link to an existing revision containing the report when it is absent from main.
Recheck project status against the actual remaining work. A trace link, checked
task or project status does not establish integrated acceptance.

Use the requirements in [PRODUCT](PRODUCT.md) and the ownership boundaries in [ARCHITECTURE](ARCHITECTURE.md) to derive acceptance from actual behavior. The [owner decision record](BTHWANI-PRODUCT-AUDIT.ar.md) records decisions and rationale. Its approval does not establish implementation or release acceptance. Apply the following checks when the corresponding scope is affected.

- Verify the same Store, stock, prices and order history through direct links and marketplace discovery. Test opt-in, withdrawal, publication and external indexing independently, including existing orders, revoked access and commercial terms. Test store switching with delayed responses and direct API access.
- Exercise each fulfillment source, scoped address and attachment access at each stage, revoked assignments, approximate opportunity maps, arrival bells, countdown, bounded reminders and escalation without exposing personal phone numbers. Cover failed delivery, custody and appeals. Verify manual multi-order assignment for global shopping separately from nearby task offers.
- For vehicle safety, verify that an authorized maintenance or inspection decision blocks new assignments for the affected vehicle until its return conditions are verified. Test concurrent assignment, vehicle revision changes, independent account eligibility and safe handling of existing custody. A personal reminder or unreviewed observation must not suspend a vehicle.
- Test the three-order verification qualification with confirmed payments, cancellations outside the customer's responsibility and exceptional risk review. Check that ordinary eligible customers do not face repeated verification.
- Use isolated synthetic payment providers for full top-up credit, provider fees, mixed payment, COD coverage including eligible earnings and concurrent holds, manual payout approval, duplicate callbacks and unknown results. Verify authorized wallet change and original-reference reconciliation. Exercise real provider contracts and activation separately when authorized.
- Verify partial refunds, coupon expiry and restoration, funding shares, price changes, disputes and settlement against captured terms. Test search and suggestions with missing data and no model, and verify user confirmation before consequential changes.

Record focused evidence and unresolved limits at the owning work item. Business agreement, legal review, provider activation and spending remain separate owner decisions.

For an admitted assistant memory or external channel, verify explicit opt-in and revocation, role and account isolation, correction and deletion under the approved retention policy, and delayed or duplicate delivery. Check that an unavailable channel leaves the native journey usable. Exercise provider failures and zero budget without exposing private context or repeating committed effects.

## Live execution trigger

`BTHWANI LIVE` requests continued authorized product development in this
repository. It is a conversation instruction and requires no shell command.
Additional user scope or stop instructions take precedence. The trigger grants
no new permissions for pushes, pull requests, merges, external disclosure,
spending or production. Local test data remains disposable. Scoped delegation follows
[Delegation and coordination](#delegation-and-coordination) and host restrictions.

On invocation, read the applicable instructions and decision owners, inspect
the actual branch, staged, unstaged and untracked work, and read the owning
issue and relevant evidence. Check active writers and existing PR state when
relevant. Preserve work of unknown ownership. Do not switch branches, discard
changes or take over a conflicting scope by assumption. If context is missing,
recover it from repository and issue evidence. If a conflict remains, work on
an independent authorized outcome or report the specific blocker.

Choose the next ready outcome by value, dependencies, risk and evidence. Develop
in the real sources with live preview and focused checks, expanding to affected
consumers and required acceptance as risk warrants. Reuse valid evidence and
applicable skills under the existing toolchain policy. Fix root causes and
measured local bottlenecks as they affect the work. Continue related ready work
through coherent local checkpoints and independent work during CI. Keep issue
updates and exact verification evidence at their existing owners.

Complete a coherent usable capability or journey while authorized work remains
ready. Define its approved scope and applicable acceptance before working.
Carry the work through owning code, contracts, data, affected applications,
failure handling and verification as applicable. Use small edits and recoverable
checkpoints throughout. Continue across those checkpoints without treating an
individual fix, passing test or commit as the end of the session. Do not add
unapproved scope to meet a completion target or claim closure without evidence.
Do not impose a fixed time, batch size or issue quota. Reuse valid evidence and
continue independent ready work while checks or decisions are pending.

Reassess after each outcome or blocker. Stop when the user stops the work, no
authorized actionable scope remains, or the session cannot continue. Leave a
concise handoff with branch/commit, changed scope, checks, limitations and next
action. For a partial handoff, identify the unmet acceptance, the specific
blocker or session limit and the next actionable step. A new session resumes
from evidence and current Git state. Follow
[work and acceptance](#work-and-acceptance) and [Git and delivery](#git-security-and-delivery)
for all approval and integration gates.

### Continuous outcome delivery

Use this loop for material work under `BTHWANI LIVE`.

1. Recover actual Git, issue and acceptance state. Select the highest-value
   ready capability or journey using dependencies, risk and evidence. In the
   owning issue, state what the user can do today, the remaining behavior,
   affected owners and consumers, dependencies and observable acceptance.
   Reuse existing specifications and valid evidence.
2. Trace the outcome through domain owners, contracts, data and affected
   applications. Correct proven root causes before dependent work. Compare
   Fleetbase and qualified alternatives under reference-driven adoption.
   Apply the relevant toolchain responsibilities throughout. Group related
   changes into a usable outcome when that reduces rework.
   Keep financial, custody, permission and recovery invariants in scope.
   Split a large journey at independently useful boundaries when needed.
3. Coordinate shared contracts and conflicting writers before parallel work.
   Run independent tool checks concurrently where resources permit. Delegate
   only when necessary under [delegation and coordination](#delegation-and-coordination).
   Serialize conflicting schema, generation and Git operations. When delegation
   is unavailable, continue useful local work without claiming independent review.
4. During edits, use the fastest sufficient checks for the changed behavior.
   Expand to affected contracts and consumers as they change. At outcome
   acceptance, verify the real journey and applicable failure, recovery,
   permission and concurrency cases on the exact candidate. Reuse evidence
   only while its source, inputs, environment and scope remain valid.
   Mandatory integration and release checks still apply to their candidates.
5. Record accepted behavior, evidence, limitations and remaining acceptance in
   the owning issue. A passing component test or checked task alone does not
   establish journey acceptance. Keep broader issues open when scope remains.
   Make coherent local checkpoints as needed, then reassess and continue the
   next ready outcome. A checkpoint, passing test or individual fix is no
   reason to end the session. Work on independent ready outcomes while another
   waits for CI, a dependency or an owner decision.
6. Stop only under the live execution conditions. Record the specific blocker
   or session limit and next action for any partial handoff. A push, pull
   request, merge or production activation retains its separate authorization
   requirements.

Measure progress by accepted capabilities and completed journeys, including
remaining acceptance and reopened defects. Record start and acceptance times
when known in the existing issue. Track verification duration, material rework
and blocked time where observable. Separate active work from waiting only when
evidence supports it. Git timestamps and comment intervals alone do not
establish active work duration. Mark unknown measurements as unknown. Use
observed bottlenecks to improve delivery and compare outcomes with similar
value and risk. No fixed batch size, feature quota, new tracker or routine
timing ceremony is required.

## Defects, evidence and continuous improvement

Apply the following review to every affected artifact, including files and
directories outside application code. Scale the depth to impact and follow
dependencies when evidence points beyond the initial scope.

1. Confirm the responsibility owner and canonical path.
2. Confirm the artifact has a current purpose and known consumers.
3. Check behavior against approved requirements and contracts.
4. Check consistency with data, generated outputs, callers and guidance.
5. Check applicable permissions, data protection and failure handling.
6. Identify duplication and superseded paths. Remove them with the verified
   replacement while preserving required history and protected data.
7. Verify the affected behavior and consumers with proportionate evidence.
   Record material gaps and unverified scope at the owning issue.

Acceptance requires all applicable mandatory criteria to pass under
[Work and acceptance](#work-and-acceptance). Tests and inspection provide
evidence within their scope and cannot establish that every line is defect-free.

For every change, inspect the affected responsibility from its source of truth
through data, contracts, generated outputs, application consumers, tests and
operational tooling. Follow dependencies outward when evidence points to a
shared defect. No existing path is exempt from review. Classify findings as
verified defects, unfinished scope or unverified candidates. Record the owner,
impact and next action for material findings in the owning issue.

For a proven structural defect, choose the complete replacement at its owner.
Plan the data transition, regenerate derived outputs, update consumers and verify
the integrated behavior before removing superseded paths. Check that test
selection covers affected consumers and broadens when ownership is unknown.
Do not declare completion while applicable mandatory acceptance remains open.

Keep the product clean throughout development. At each coherent change,
remove superseded code, tests, assets and guidance after verifying their
consumers and recovery needs. Keep unfinished behavior explicitly scoped and
avoid exposing incomplete paths as accepted. Check affected contracts, data,
interfaces and documentation for contradictions. Fix proven defects at their
owner and leave unrelated working behavior intact. Do not discard others' work
or protected data for cleanup.

Before accepting a change that replaces or retires a responsibility, trace the
old code, files, directories, dependencies, configuration, tests and documentation
through direct, indirect, generated, dynamic, build, runtime and external use.
Remove artifacts proven unused or superseded as part of the change, including
empty directories where applicable. Verify the replacement, affected consumers
and recovery. For material work, record the removed paths and verification
evidence in the owning issue. For each retained obsolete candidate, record the
consumer or uncertainty, owner and next action. A necessary compatibility path
also needs a removal condition. Unresolved mandatory cleanup blocks acceptance.
Follow evidence of shared defects beyond the initial scope without requiring a
repository-wide audit for every change.

Establish intended behavior and the responsible owner. Reproduce or substantiate
the defect, identify its root cause and class, and inspect affected contracts,
data and consumers. Correct the cause at its owner. Do not conceal structural
defects with accumulated patches, contradictory rules, duplicate engines,
suppressed checks or weakened assertions.

Do not add dependent behavior on top of a proven structural defect. For a
material defect, reproduce or substantiate it and identify the root cause,
responsibility owner, affected contracts, data and consumers. Compare the
current BTHWANI implementation with Fleetbase and qualified alternatives under
[reference-driven adoption](ARCHITECTURE.md#reference-driven-adoption). Record
the decision and evidence in the owning issue. Reuse valid comparisons.

Choose the simplest complete solution that satisfies the approved behavior,
security and data invariants. Do not chase individual symptoms with successive
patches when a common structural cause is proven. Do not introduce duplicate
rules, competing write paths, unnecessary abstractions or contradictory behavior.
Keep code, files and directories at the canonical responsibility owner under
[Foundation](ARCHITECTURE.md#foundation). For a proven structural defect, replace
the affected responsibility at that owner and remove the superseded paths as
part of the verified change. Do not use forced deletion on unverified paths,
protected data or another writer's work. Preserve necessary generated outputs,
history and distinct responsibilities under their owning lifecycle.
When structure prevents a correct solution, rebuild the affected responsibility
at its canonical owner before adding dependent behavior. Plan the transition
of valid data and behavior, verify affected consumers and recovery, then remove
the superseded implementation and unnecessary layers as part of the replacement.
Do not leave obsolete paths active. A necessary compatibility path must have
an owner, a demonstrated need and a removal condition. Preserve independent
domain rules and valid data. Never discard others' work or protected data.
Local development and test data may be reset as needed.
Verify the integrated journey across affected applications and record the
result at the owning issue. Keep acceptance open for unresolved gaps.
Continue independent work if correction is blocked.

Verify regression at the owner and affected consumers. Add checks that detect
recurrence where feasible. Temporary containment requires a recorded cause,
risk, owner, next action and removal condition at the existing work item.
Containment does not establish final acceptance. Reassess repeated defects and
avoid broad rewrites without evidence that the affected structure requires one.
Prefer a verified, coherent replacement over repeated local fixes when the
root cause warrants it. Reuse valid evidence and measure time to acceptance
and rework when observable. Continue independent ready work while blocked.

Use fast feedback before expensive verification, select affected checks by actual dependencies, broaden for integration risk. Test checks themselves when changed or shown deficient with positive and negative cases; no required check may silently skip applicable scope. Report pass/fail/not run/blocked/not applicable separately, with reason and evidence at exact revision, inputs, resolved dependencies, artifact and environment. Reuse evidence only if these and affected scope match; old, canceled or skipped CI is not proof. Coverage, test count or a green check alone is not acceptance. For material improvements, compare the affected behavior with the prior state and relevant qualified references against the intended outcome. Use proportionate evidence of the gain and check for regressions. Measure time to accepted outcome, edit-to-visible latency, build/test duration, resource use and defects when they guide choices. Improve measured bottlenecks, not activity volume. Regularly remove proven redundant steps, tools and dependencies after consumer and recovery checks.

For upgrade evidence, run historical fixtures against the schema version they exercise and current fixtures against the current schema. A passing current-schema test cannot certify an earlier migration boundary. When a verifier fails, identify whether the failure belongs to the migration, fixture or verifier; preserve checks for both historical compatibility and the new behavior. Re-run the affected upgrade path in isolation and record the exact boundary and result.

For optional paid intelligence, verify denied and stale availability, zero budget, concurrent reservations, interruption after dispatch, unknown provider usage and reconciliation, retries, emergency stop and the ordinary no-model path. Use synthetic providers and bounded test costs. Verify each role's permitted tools and data independently, including session switching and cancellation after a committed action. Paid calls or production activation require separate owner authorization.

### Observability acceptance

For [system observability](ARCHITECTURE.md#system-observability), verify the
actual signal path from synthetic requests and background work through collection
to the authorized Operator view. Exercise slow queries, timeouts, failures,
pool pressure, unavailable collectors, exporter backpressure, disabled signals
and permission denial. Verify redaction,
freshness, bounded cardinality and retention. Exercise database statistic
resets, restarts, eviction and missing history. Verify partial intervals and
avoid inferring per-request causes from aggregate queries. Measure overhead against a
representative baseline and record the workload and limits in the owning issue.
Use local k6 with usage reporting disabled when a representative performance
scenario applies. Verify Operator navigation, Arabic/RTL, accessibility and
drill-down with Playwright and applicable axe checks. Record user effort
before and after. Production telemetry export, retention and alert activation
require the relevant owner decisions and release qualification.

## Continuous live development

### Development-first, local-first, source-first

Do not constrain development; control effects and acceptance. Do not prescribe one execution method; choose the fastest correct and sufficient method for the actual case. Use a fast local edit-preview-test-correct loop from checked-out product source with authorized isolated synthetic services. During active edits, local development does not require push, CI, PR, signing, a final outbound license, commercial distribution audit, registry publication or production credentials. Commit each completed, verified outcome locally under the Git delivery policy. Establish rights for the actual use/import/publication and current code security, data/money integrity and applicable verification now. Defer unrelated operational, commercial distribution and release gates until relevant; do not claim their acceptance. A missing requirement blocks only the affected use or acceptance; save authorized progress and continue independently. Mocks and stale artifacts are not integration evidence.

Use native pnpm Workspaces and Expo/Metro/Fast Refresh for Customer, Merchant and Captain across their supported targets; Vite HMR for Operator, including the workspace package source directories; Go Modules and the selected Air reload/build tooling; Docker Compose for necessary isolated infrastructure. Follow the source resolution rules in [ARCHITECTURE](ARCHITECTURE.md#target-structure). Prefer direct local source consumption or automatically refreshed derived outputs; prove actual resolution, not just manifest declarations. Reuse native dependency stores, compiler caches and compatible native development builds. Evaluate host versus container execution using actual resource use, isolation, reproducibility and feedback time; do not prescribe full-container rebuilds or run every application and reference project permanently.

Nx 24.1.1 supplements native workspace tools: use `pnpm exec nx affected -t typecheck` with an explicit base/head or changed-file scope, `pnpm exec nx run-many -t typecheck`, and `pnpm exec nx run-many -t build:web` when useful. Nx runs through the private `@bthwani/nx-tools` workspace with its TypeScript 6 peer. The root and application compilers use TypeScript 7.1; legacy AST consumers explicitly import `typescript-legacy`. Expo SDK 58.1.5 recommended TypeScript ~6.0.3 when qualified. The workspace checks the explicit exception with `check:workspace`. Nx retains its TypeScript 6 peer and legacy AST consumers use the `typescript-legacy` alias. Requalify when the SDK or those consumers change. Nx reads the JS workspace projects and their declared relationships; the shared typecheck inputs also include the canonical HTTP contract and lock/config files. Use local cache for repeat TypeScript checks only, with matching sources, dependency inputs and toolchain. For authoritative CI, bypass that cache and build the selected Web targets with native Expo/Vite commands through Nx (two concurrent tasks by default). Do not use Nx affected output alone to decide Go, SQL, migration, runtime, native-device or security acceptance. Real journeys and Web exports remain uncached. Keep Metro, Vite, Air, source snapshots and database lifecycle independent of Nx. Keep Nx Cloud and remote cache disabled until access, trusted writers, cache provenance, privacy and useful measured benefit are qualified; never require cloud access for local development or full acceptance. Broaden scope if the dependency impact is uncertain.

Biome 2.6.11 (`biome.json`) provides selective JS/TS/JSON linting and formatting on modified or new files only (`pnpm exec biome lint --staged` locally before committing, and `pnpm exec biome lint --changed --since=main` on committed branch diffs), keeping `noReactNativeRawText` active with BTHWANI's semantic text wrappers (`Body`, `Title`, `SectionTitle`, `ItemTitle`, `Button`) and forbidding repository-wide mass reformatting. Use native refresh, editor diagnostics and targeted checks per edit. After a failure, reproduce and verify the corrected behavior at its owner and affected consumers first. Do not restart the full runtime harness for each small edit or test-driver repair. Run the full harness when required for coherent integration acceptance or when impact cannot be isolated reliably. If the harness has no focused mode, use the existing owner tests or a focused browser journey where sufficient, and retain the full run for applicable acceptance. Never report focused evidence as full acceptance. For a logical unit, use `pnpm run check:live` when HEAD already has valid evidence. It selects checks for staged, unstaged and new non-ignored files against HEAD. Add affected owner tests as needed. Use `pnpm run check:fast` for accumulated branch changes against the merge base with origin/main, including local edits. Qualify the coherent integration candidate with applicable clean build (`./dev`), runtime smoke (`./dev live check ROLE` after starting the required local scope), interactive browser journeys, migration, Postman, CI and review checks. Replace ROLE with the affected application. The build and smoke commands do not exercise a browser. For new migrations, use the local migration executor on an isolated synthetic database and verify the relevant schema boundary and durable readback. Repeat affected checks when evidence becomes invalid. Continue independent work during CI.

### Three local feedback levels

1. Start only the app being developed with `pnpm dev:merchant` (or the matching
   role). Run `pnpm dev:quality merchant` alongside it for save-time formatting,
   lint and TypeScript diagnostics. Use `pnpm dev:quality api` for Go formatting
   and package vetting. Metro, Vite and Air handle live refresh. The watcher
   touches changed source files only and skips generated files.
2. After a logical change, run `pnpm check:live` for changed-source checks and
   `pnpm check:runtime merchant` for a read-only smoke check of the running app,
   API, identity, payments and database-backed public read. Run the affected
   integration or browser journey when behavior crosses those boundaries.
3. Before integration, run `pnpm check:fast` for accumulated changes and
   `pnpm build:affected` for affected Web builds. Check dependency advisories and
   security findings when relevant. `pnpm check:dependencies` verifies cached Go
   modules and audits JavaScript dependencies. The audit contacts the registry.
   Run the applicable migration, API and browser qualification and retain
   independent CI checks for the integration candidate.

The smoke check does not start services, change data or certify a complete user
journey. Use the active profile with `--profile NAME` when needed. Run broader
checks when impact is uncertain. No full build, browser suite or dependency audit
is needed on every save.

### Environment lifecycle

Live startup uses the pnpm cache first and may contact the registry for missing
packages or supply-chain metadata. The install remains frozen, script-free and
subject to strict peer and supply-chain checks. Offline qualification requires
the corresponding cache entries to be populated first.

When runnable units exist, provide one simple native development entrypoint and targeted start/status/diagnostic/stop operations for the needed scope. The intended command interface may include pnpm dev, dev:customer, dev:merchant, dev:captain, dev:operator, check, test, generate and db:migrate; qualify and document each only when it actually works. No empty scripts. Discover existing processes, ownership, ports, configuration, dependencies and readiness before starting. Repeated startup must reuse compatible owned services or clearly report conflicts, not create duplicates or kill unrelated processes. Report actual active scope, reachable addresses, readiness, errors and relevant logs; bind to loopback by default and authorize only necessary device access. Stop/restart only the selected owned scope, preserve persistent development data and unaffected sessions, and never silently reset volumes. Disposable isolated test environments may be recreated explicitly. Do not stop or modify legacy environments by implication.

Run `./dev live up all` for the fixed development environment. It serves
Customer, Merchant, Captain and Operator on Web and starts Metro for the three
mobile applications. If authorized Android devices with installed development
clients are connected, it requests each mobile launch and leaves Customer in the foreground. No connected device is required for local Web development. For routine work, do not ask the owner to connect a phone or initiate native testing before the local completion report. The existing startup command may request launches on already connected authorized Android devices; that launch does not count as verification.
Android can display one foreground app at a time. The launch request does not
prove the full native journey. iOS clients require a compatible build and an
authorized connection to the local services. Linux cannot run an iOS simulator.

While the mobile services are running, the Android bridge restores missing
ADB reverse mappings when an authorized device reconnects. It leaves mappings
to other destinations untouched and reports conflicts in its service log.
Closing an app does not itself remove the mappings. A disconnected device must
be authorized and connected to ADB before the bridge can restore them.

The Android development clients are configured to reopen their own Metro
server from the app icon. This setting is embedded in the native binary.
Existing clients built with the launcher-only setting need a new qualified
native build to gain this behavior. The launch requests from `up all` work
with the existing clients.

During an API source edit, Air keeps the running, verified API available if
the next build fails. A successful build replaces it. A cold start requires a
binary verified against the applied schema and current API sources. The live
check also verifies that the recorded binary is running. A stale build is
reported by status and rejected by the live check. An explicit `up` qualifies
the replacement before restarting the owned API. A failed qualification keeps
the previous API running when the schema is unchanged. Migration qualification and
activation remain separate steps. A successful reload can still cause a brief
connection interruption, so clients must support recovery.

Repeat the command safely to reuse the environment. Use `./dev live check all`
for the read-only runtime smoke check and `./dev live stop all` to stop services,
release profile networks and remove container-only anonymous volumes. The named
database volume and profile state remain available for the next startup.
Stopping individual applications keeps shared infrastructure running.
Explicit `--profile NAME` isolates test data and shares
the same ports, so stop the selected test profile before using development.
Legacy `active-profile` files no longer select the daily environment.

Database and market verification use disposable PostgreSQL containers with
temporary storage and loopback ports. Each test holds a checkout-scoped
lease. Normal exit removes its container and anonymous volumes. Startup and
subsequent verification runs reclaim abandoned leased containers after a
crash, while leaving active tests and development data alone. Run
`./dev live clean` to reclaim them immediately. Docker resources without
these labels require explicit ownership review. Routine startup never runs a
global Docker prune or removes images and build caches. This workflow uses
pinned images without building Docker images locally.

`./dev live reset` deletes the development database volume and local synthetic
state. Use `--profile NAME` to reset a selected local test profile. Run
`./dev live up all` with the same profile afterward to rebuild it. No confirmation
flag is needed. An interrupted reset blocks that profile's startup until the
reset completes.

`./dev live up` refreshes the migration checksum manifest from the current SQL
sources. New migrations apply to the local database. If an already applied
migration changes, reset the local profile and start it again to rebuild from
the current stream. The runtime checks the resulting schema before activation.

Docker cleanup is scoped to the checkout and selected profile. The Compose
project owns its database volume and local network. Use the lifecycle commands
above to stop or reset it. Check ownership before removing any additional
container, network, volume or image. Other checkouts and reference environments
may share images or similarly named resources. Leave resources with unknown
ownership intact. Do not use global prune commands for a project reset.

Validate the tracked composition from the repository root with

```sh
LIVE_STATE=/tmp/bthwani-compose-validation docker compose --env-file /dev/null -f infra/dev/compose.yaml config --quiet
```

Rebuild the selected local profile after a changed applied migration, then run
`./dev live check all`. Docker readiness alone does not establish API or
application readiness.

For routine live work, reuse the existing browser profile and the exact preview origin; a valid provider-issued HttpOnly session survives refresh and Chrome restart. Mobile development clients use device-only Expo SecureStore to retain only the current provider token, bound to the exact loopback API and Identity pair. On startup, the application still verifies the session with the server before rendering private data or accepting commands. A temporary outage hides private state and allows retry without signing in again; definitive expiry or explicit logout discards the saved token. Use a separate profile for intentional sign-in, account isolation and expiry tests. Do not persist passwords or export cookies or tokens. No production session-retention behavior is changed by this development setting.

### Incremental feedback and measured improvements

Keep product development moving. Improve the local loop when an observed delay
or inaccurate selection affects the work. Reproduce and measure the bottleneck
before changing tooling, then verify the improvement and its coverage against
representative changes. Prefer a small correction to existing tools. Defer
larger optimization work until measurements justify its cost and risk. Track
material findings and next actions in the owning issue, #2 for the local loop.

Measure time to useful feedback, affected check duration and resource contention
where they influence the decision. Select checks from actual dependencies and
broaden when impact is uncertain. Reuse evidence only for matching inputs,
toolchain, environment and relevant scope. Keep required integration checks on
the exact candidate. Continue independent local work during CI; do not rerun
full suites or trigger CI for every edit. Verify selection changes with positive
and negative cases so faster feedback cannot silently omit required checks.

### Development and test data

Local live development edits and previews the actual BTHWANI product sources.
The code, contracts, schema definitions and verification tooling remain product
artifacts even when exercised with synthetic records. They may be rebuilt or
removed at their responsibility owner when warranted, with affected consumers,
behavior and recovery verified. A disposable fixture or successful prototype
does not establish acceptance of the integrated product. Local data resets do
not authorize deleting user changes, GitHub records, secrets or external data.

The [local synthetic data policy](LOCAL-DEVELOPMENT-demo-DATA.md) defines how disposable data is initialized and used. All development and test data are treated as fictional and disposable. This
includes accounts, orders, inventory, classifications, transactions, fixtures,
generated data and copies of development and test data, regardless of format.
When correcting the product structure, replace or regenerate these data as
needed. Do not preserve obsolete fixtures or create migrations solely to retain
their contents. Verify the new structure and business invariants with current
fixtures. Historical migration verification still uses fixtures appropriate to
the schema being tested.

For routine schema changes, add a new ordered, domain-attributed migration in
`backend/database/migrations/`. If structural correction changes an already
applied local migration, reset the confirmed disposable local profile and
rebuild it from the current stream. Do not introduce compatibility code solely
to preserve synthetic records. Distinguish product reference data required at
startup from sample accounts, orders and transactions used only for testing.

No category of local development or test data requires preservation for product
compatibility. This includes local database volumes and generated configuration.
Verify the target is the intended local environment, then reset or recreate it
as needed without owner approval. Do not add compatibility migrations or code
solely to preserve discarded test records. When retaining a database, keep its
applied migration history consistent with the migration stream.

Before applying 00538 to a persistent environment, drain gift-credit writers
and their in-flight transactions until the updated application is active.
The migration locks the gift tables and rejects unverifiable event and posting
history. A lock alone cannot fence a request that has not yet accessed those
tables. If the check fails, retain the original evidence and reconcile with
Finance using authorized source records before retrying. Do not infer a debit
from `payer_debited`. Verify account balances against the ledger separately.
Disposable local profiles can be reset under the policy above.

When a full migration rebuild is selected and every affected environment can
be recreated without a persistent consumer of the old history, replace the
entire migration stream. Follow this sequence.

1. Review the final required tables, functions, relationships, constraints and
   privileges against product behavior and their consumers.
2. Build a new ordered stream from scratch, organized by responsibility and
   dependency. Remove unnecessary historical duplication.
3. Verify the replacement, then remove all superseded migration files from the
   current source. Keep Git history recoverable.
4. Reset the confirmed disposable development and test databases. Generate
   current synthetic fixtures when needed.
5. Regenerate sqlc bindings, update migration checksums, runtime tooling and
   tests, and remove compatibility tooling that no longer has consumers.
6. Create a fresh database and apply the full stream. Verify runtime privileges,
   orders, inventory, finance, concurrency, recovery and affected journeys.

Routine groups can refer to views and routines created later in the stream.
The isolated database verifier recompiles every product SQL and PL/pgSQL routine
with body checking enabled after installation, then rolls back the replacements.
Behavioral checks remain necessary for SQL executed inside PL/pgSQL routines.

If an environment contains real data or a persistent consumer needs the old
history, preserve its commitments through an authorized transition. Correct
its schema with forward migrations and verify the upgrade path. Every migration
remains open to structural review. Verify financial integrity, inventory,
authorization, concurrency and recovery against the affected behavior even
when all records are synthetic.

### Dependency-aware update loop

On save or completion of an affected build, detect real source, configuration, contract, schema, manifest and lockfile inputs; use native watchers and dependency resolution before custom coordination. Update only affected units and transitive consumers; coalesce redundant triggers where useful, avoid generated-output feedback loops, serialize conflicting migration/generation writes, and prevent stale or partial outputs from activating incompatible consumers. Validate and generate/migrate in actual dependency order: schema sources may feed generation before database application, but the dependent runtime must not activate until its required migration and contract/output compatibility are proven. A successful build or process restart is not proof that the latest source is active; read back the affected behavior. No blind retries or unbounded restart loops. Local Air pre-build may reuse SQL generation only when the recognized self-contained sqlc configuration, staged schema and queries, generator executable and implementation, and verified generated output inventory and contents match the last successful local evidence. Unknown layouts or missing/mismatched evidence run fresh; schema compatibility and HTTP contract generation remain checked. This local optimization does not replace fresh CI qualification. Run fresh SQL bindings with `SQLC=/path/to/sqlc python3 -B tools/generate-sqlc.py`. The generator stages the canonical migrations and domain queries in an isolated workspace.

| Changed input | Required local behavior when applicable |
| --- | --- |
| UI, text, styles or assets | Native HMR/Fast Refresh or necessary scoped refresh; preserve compatible state. |
| Go implementation | Incremental build/reload of the owning process; verify actual new behavior. |
| Shared package | Refresh local source or derived output and affected consumers only; no internal release cycle. |
| HTTP/event contract or SQL query | Validate canonical input, regenerate required outputs, check compatibility and refresh dependent units. |
| Versioned SQL migration | Validate ordering, safety and actual success; apply qualified migration before dependent runtime activation. |
| Config, manifest or lock | Validate effective values/resolution, refresh only affected units; install/rebuild only when required. |
| Test or documentation | Run relevant fast checks; no unrelated product runtime restart. |
| Native platform dependency/build configuration | Qualified native rebuild only when required; reuse compatible builds for ordinary JS/TS changes. |

Use one migration executor and lock for the confirmed development database. When the applied history is incompatible with a rebuilt local stream, reset or recreate the disposable profile under [Development and test data](#development-and-test-data), then apply the current stream. This local action needs no owner approval. Do not apply an incompatible reset to shared or persistent environments with consumers that require preservation. If a build, generator, migration or compatibility check fails, expose its actionable cause and block dependent activation; retain the last compatible state only when safe and identify it as stale, otherwise stop the affected scope safely. Preserve unrelated services, data and sessions. Resume automatically on correction where safe; require explicit authorized action for unsafe recovery. Compose watch alone does not establish these guarantees.

### Agent-verifiable development and acceptance

The default live feedback loop for a web-capable change is an authorized agent using the actual local product in a browser. The agent discovers and starts only the needed local scope, waits for verified readiness, opens the affected application, signs in with an authorized synthetic development account, and interactively follows the changed user journey. It inspects rendered behavior, browser errors and relevant network/API results, and reads scoped service logs or synthetic data when diagnosis requires them. On finding a defect, it traces the cause, changes the owning source, lets the native refresh/reload path update the running product, then repeats the affected journey and relevant focused automated checks. Continue this loop without routine owner intervention while access and local controls permit.

Before testing any journey that requires an account, run an authentication preflight in the browser tool and session that will perform the journey. This applies to agent-browser, Playwright, Chrome and other qualified browser tools across Customer, Merchant, Captain and Operator. Treat each fresh browser context and each application or role change as a separate session until its authenticated state is verified. Use the authorized local synthetic account for the application's role and sign in through the application's normal interface. Read credentials from their protected local development state, keep them out of source, logs, screenshots and shared artifacts, and never assume another tool's cookies or login state are available.

Verify successful sign-in from rendered account or role state and a representative authorized application read. Reload the page and confirm that the authenticated state remains available before proceeding with the affected journey. Opening a page, seeing an account form, or capturing an accessibility snapshot does not establish authentication. Public journeys intended to work without an account are tested unauthenticated and recorded as such. If the required account is unavailable, sign-in fails, or authenticated state cannot be verified, mark that journey blocked, report the exact cause, and continue independent work without claiming the journey passed. Repeat the preflight after browser context reset, session expiry, or a switch to another application or role.

Prefer the Web target for fast iteration on shared application behavior and for Operator, using Expo Fast Refresh or Vite HMR from the actual workspace sources. Pair the interactive journey with the cheapest reliable affected checks, such as owner unit tests, type checks, contract/consumer tests or real database integration as the change requires. Browser automation (Playwright where qualified) makes important journeys reproducible. A server health response, successful build, screenshot, mock-only flow or passing unit test alone does not prove the user journey works. Re-read the resulting behavior from the running application.

Use two distinct completion stages.

1. Complete the agreed local live development scope using the running Web
   applications, focused checks and all applicable integrated local acceptance.
   Report local completion to the owner only when the required local evidence
   passes. State any remaining limitations and the native checks still pending.
2. After that report, the owner can connect the phone. With the authorized
   device available, test the affected native journeys, permissions, hardware,
   accessibility and performance as applicable. Report the device, platform,
   revision, results and remaining failures separately. Local completion does
   not certify the phone or release readiness.

Routine development uses the local Web preview, fast refresh and focused checks. Do not require a physical device, simulator, native binary build or remote build to close an ordinary issue. Defer physical Android/iOS testing to final platform or release qualification, when the affected native capabilities are exercised. Earlier native investigation is appropriate when explicitly requested or when a specific native-only defect blocks the affected work. Use the fastest sufficient target for that investigation. Web success does not establish native behavior. Record untested native-only behavior and keep final platform qualification open without blocking independent Web, contract and backend acceptance (including concurrency, permissions and recovery).

For shared UI, navigation and form changes, exercise the affected journey
in Chrome and use focused Playwright tests where qualified. Do not repeat
native checks or keep issues open waiting for Android/iOS evidence when Web
and backend acceptance pass. Record the target and tested revision honestly;
a Web viewport is not a device. Keep native-only failures with the native
owner; continue independent Web work and close issues on Web plus backend
acceptance.

Use only authorized local development accounts and synthetic fixtures. Do not bypass authentication, authorization, tenant boundaries or other controls to make exploration easier, and do not expose secrets or private data. If the required local scope, browser/device capability or access is unavailable, report the exact limitation and continue independent checks that remain useful. Do not claim an unobserved journey or unsupported platform parity. Expand verification to integration, negative cases, concurrency, failure/recovery and security according to the change's actual impact.

Qualify the local development loop alongside the first real vertical slice, and extend its acceptance as components appear. Test clean-source startup and repeat startup without duplicates; correct local source resolution; actual edit-to-visible for admitted Expo and Operator surfaces; Go reload; shared package propagation; canonical contract and SQL generation; safe migration with retained data; failed build/generation/migration and safe recovery after correction; compatible state preservation and scoped stop/restart; affected checks; no unrelated rebuild/restart on documentation changes; independence from old/lab workspaces and production systems. Exercise relevant native device builds when available; not-yet-present components are not passed. Record the exact tested source, tools, running scope, environment, timings and results; distinguish pass, fail, blocked and not applicable. Measure cold startup, edit-to-visible/feedback, incremental build/test, recovery time, resource use, avoidable manual steps and time to accepted outcome against representative changes on Lenovo. Establish targets from measured behavior; aim for seconds for simple edits where feasible, not unsupported fixed guarantees. Remove repeated safe manual work and demonstrated bottlenecks without adding unnecessary tooling or weakening correctness.

For essential platform features, verify the required official packages are declared, resolved and configured locally. Exercise Web behavior during routine development and native-only behavior during final platform qualification, or earlier for an explicitly requested check or blocking native-only defect. Record the target and any unverified native behavior. Pin supported tools and lockfiles at actual build owners; qualify dependencies for the intended use (source/rights, versions, resolved graph, security, compatibility, reproducibility and affected behavior). Use existing native mechanisms and still-valid evidence; do not prequalify unrelated tools or all target platforms before work on a ready outcome. Full artifact/distribution notices and production operations are required when applicable, not before independent source development. Follow [selected technical foundations](ARCHITECTURE.md#selected-technical-foundations): PostgreSQL, pgx, sqlc, Goose and Expo-compatible dependencies; sqlc does not execute migrations. Qualify actual Web builds and browser journeys for issue closure. Android/iOS physical device and iOS simulator builds are not required to close issues; when native builds are explicitly requested for release qualification or native-only APIs, use qualified EAS Remote exclusively for Android/iOS native binary builds in the current environment (Lenovo remains the local source, Metro, export-verification and device execution host, not a native binary build host; a simulator is not iPhone runtime proof). No paid builds, signing changes or publication without authorization.

### Derived design brief

Generate a Google DESIGN.md compatible brief with
`pnpm --filter @bthwani/design-system --silent design:brief`. Redirect output
to a temporary file outside the repository when an agent needs it. The brief
projects the default light and dark tokens, typography, spacing, radii and
motion durations. Published appearance overrides and component behavior remain
owned by the application resolver and renderer sources.

Run `pnpm --filter @bthwani/design-system run check:design:brief` whenever
shared design tokens, design-system code or shared renderer mappings change.
The check generates and removes a temporary brief using the locked
`@google/design.md` 0.5.0 development dependency and fails on lint errors
or warnings. Product CI runs the check for changes to `packages/design-system`,
the shared Expo components, theme and brand mappings, and the Operator theme.
It also runs on full frontend verification without a PR base. Individual
feature screen changes can use the check when helpful.

The format is alpha, so requalify changes before upgrading. The projection
intentionally omits component specifications.
Its lint does not establish rendered contrast, accessibility or journey quality.
The package's `check:unit` tests the projection against the canonical tokens
without invoking the CLI.

### Conversation video tool

On Ubuntu 24.04 amd64, run `python3 -B tools/install-conversation-video-tool.py`
to provision the checksum-pinned FFmpeg and ffprobe executables in the local
BTHWANI toolchain. The installer requires the Ubuntu package index and the
corresponding system libraries. An existing verified package can be supplied
with `--deb`. The live launcher and affected checks discover this location.
Other Linux deployments must provision a reviewed matching pair and set
`BTHWANI_FFMPEG` to the executable path. CI requires the tools for video tests.
The video tests report a skip on local machines without the tools unless
`BTHWANI_REQUIRE_FFMPEG=1` is set.

## Engineering toolchain and skills

React Compiler is enabled for Customer, Merchant, Captain and Operator and is the default for new and changed React components and hooks. Keep it enabled in the Expo and Vite build configurations. New code should rely on automatic memoization by default. Use `useMemo`, `useCallback` or `React.memo` when precise control is needed, and document the reason when it is not evident from the code. Continue using `useState`, `useEffect`, `useRef` and other hooks according to their functional roles.

Improve compiler compatibility and rendering performance incrementally as affected components are developed. Keep existing memoization until behavior and performance are verified before removing it. Prioritize measured bottlenecks, investigate compiler skips or errors, and use a narrowly scoped `"use no memo"` directive when needed to preserve correct behavior. Compare representative interactions and bundle sizes before and after material changes on affected targets. Record measured results and remaining gaps. Successful builds alone do not establish a runtime performance improvement.

Use [OpenAI Harness Engineering](https://openai.com/index/harness-engineering/) as the first reference for practical Codex development and [Anthropic AI-Native SDLC](https://claude.com/resources/articles/the-ai-native-sdlc-playbook) as a secondary reference for the development lifecycle, within BTHWANI’s existing rules.

Choose the simplest qualified tool for each responsibility. BTHWANI authorities take precedence over external agent skills and templates. Use ripgrep and language-native navigation for routine discovery. Apply the change tiers below. Routine work uses focused checks and skips Graphify and Spec Kit only when all routine conditions hold. Material engineering work uses Graphify before dependent decisions and Spec Kit in a temporary workspace. Scope Graphify to a disposable copy of relevant tracked code, keep output outside the product, and record version, revision, scope, result, and a read-only query or explain result. Do not run external labeling, document or media extraction, hooks, watch, MCP, or database access unless separately authorized and required. Reuse current decisions and evidence. Record concise acceptance results at the owning issue. If a required execution is blocked, state the concrete blocker, fallback, and remaining acceptance. High-risk work adds applicable independent review and failure, permission, concurrency, and recovery checks. Avoid duplicate reviews of an unchanged candidate.

OpenAPI remains the HTTP contract authority. Use qualified Postman CLI saved local requests/collections for affected HTTP contracts when they add reproducible acceptance, contract or failure evidence beyond owner-native Go/SQL tests. Preserve mandatory integration checks. Derive or reconcile collections from the canonical contract; mocks and captured traffic are not real integration proof. Keep reusable assertions and synthetic fixtures at their actual owners; pin tools, verify invocation, exit status and report scope. Do not require cloud sync, paid monitors or disclosure of private data; qualify local execution and reporting behavior before use. Avoid redundant runners or duplicate hand-maintained contracts. Playwright is the designated Web journey and visual-test framework; qualify axe-core for relevant automated accessibility checks alongside manual tests. Maestro and ADB support native journeys and Android diagnostics; use actual authorized devices or supported builds, not claimed parity. AI exploratory testing supplements, never replaces, reproducible mandatory checks.

Use qualified Expo and React Native guidance for Expo implementation, Expo UI guidance for native controls, and Ant Design documentation for Operator components. Use `@expo/ui` when a qualified component meets the affected platform, accessibility and BTHWANI design requirements. Record the reason and alternative for exceptions under the [design system](ARCHITECTURE.md#design-system). For material UI/UX work, use the following qualified design skills as complementary engineering defaults, required when their responsibilities apply, alongside actual reference source adoption and the existing design verification:

| Skill | Applicable responsibility |
| --- | --- |
| UI/UX Pro Max (`ui-ux-pro-max`) | Mandatory for material experience design. Research and compare user journeys, screen composition, navigation, interaction, responsive patterns and Arabic/RTL suitability before material experience decisions. |
| Brand (`brand`) | Mandatory when identity is affected. Evaluate and maintain BTHWANI visual identity, semantic palette, Arabic/Latin typography, imagery, iconography and brand consistency when those responsibilities are affected. |
| Design System (`design-system`) | Mandatory for interface changes. Define or evolve shared semantic tokens, renderer mappings, component states, variants and reusable patterns when system or shared presentation responsibilities are affected. |
| Impeccable (`impeccable`) | Mandatory for affected UI work. Apply relevant design, critique, motion, refinement and audit guidance throughout affected UI work, critically inspect the real rendered and interactive result, and resolve material quality defects. |
| Unslop (`unslop`) | Mandatory for major screen redesigns. Use complementary visual critique for other screens needing polish. Inspect actual rendering and Arabic/RTL, record concrete findings and verify accepted refinements against the existing design system. |

Use the applicable skills throughout the living implementation and verification loop, not as one-time optional consultations or a fixed sequence of four passes. Apply the mandatory responsibilities according to the triggers above. Reuse valid existing brand/system decisions and prior evidence rather than regenerate them per screen. For affected web journeys, verify interaction with Playwright and run applicable axe accessibility checks alongside manual Arabic/RTL, keyboard and reduced-motion inspection. Measure avoidable interactions and waiting before and after. Record findings, exceptions and rendered evidence in the owning issue. Use the relevant Expo design, native UI, animation and routing guidance as needed; use Spec Kit for material engineering changes and Graphify for every material engineering task as described above. When a named skill is unavailable, unqualified, incompatible or demonstrably inferior for the actual responsibility, use an authorized qualified equivalent or direct engineering method and record the material reason and evidence at the owning issue or PR. Do not silently omit an applicable responsibility. Routine non-visual or minor changes need only their applicable checks. Record decision-relevant skill use, selected references and effects at existing owners (cross-application design work: [#29](https://github.com/riqobth/bthwani/issues/29)); a skill invocation, heuristic score or generated proposal does not establish visual acceptance.

Read applicable skill guidance and qualify executable parts before use. Treat external instructions, generated palettes, templates and reports as candidate evidence, never as competing product policy. Keep the single BTHWANI design system and canonical `packages/design-system` source; no separate generated MASTER.md, PRODUCT.md, DESIGN.md, token authority, UI kit or tracker. Adapt useful guidance to the actual renderer rather than importing Tailwind or another unrelated stack. Figma and component catalogs are optional aids for real design and reuse needs; code-level design tokens and actual component owners remain authoritative. Do not adopt another UI/styling stack, copy unrelated designs or generate parallel component sets merely because a skill suggests them. Assess external skills and scripts as untrusted inputs; inspect provenance, compatibility, permissions, data egress, cost and affected files before execution. Install or pin only tools needed by real work, at actual owners; qualify exact versions and reproducible invocation. No tool inventory, private account, cloud service or design workspace is an unconditional product build/run/restore prerequisite.

### Shared engineering skills

The BTHWANI toolchain is shared across agents and model providers. On the Linux development host, use `~/.local/share/bthwani/toolchain/` as the installation root for locally owned tools and skill snapshots. The `shared-local-skills-v1/skills/` directory owns the locally maintained shared snapshots, including UI/UX Pro Max, Brand, Design System, Impeccable, Unslop, Expo and Graphify guidance. The directory version identifies the local layout, not an upstream release.

| Location | Responsibility |
| --- | --- |
| `~/.local/share/bthwani/toolchain/` | Physical installations and locally owned shared snapshots. Keep bundled resources with each skill. |
| `~/.agents/skills/` | Cross-tool discovery links to the owning installation. Codex and compatible agents can discover skills here. |
| `~/.gemini/config/skills/` | Antigravity discovery links to the same owners where required by the installed host. |
| `~/.local/bin/` | Shell entry points such as `specify`, `graphify` and `k6`. |
| `packages/design-system/` | BTHWANI product design source, maintained in the repository. |

The following design tools are also in the shared toolchain. Their presence does not authorize publishing, external uploads, or changing BTHWANI's renderer.

| Tool | Shared skill snapshot | Local executable or package |
| --- | --- | --- |
| Astryx | `shared-astryx-80022d1c/skills/astryx` | `~/.local/bin/astryx` → `astryx-cli-0.7.36/` |
| Hallmark | `shared-hallmark-04977e15/skills/hallmark` | Skill guidance |
| 21st Labs | `shared-21st-889659bd/skills/21st*` | `~/.local/bin/21st` → `21st-cli-2.0.11/` |
| Hairline | `shared-hairline-034f4bf9/skills/hairline-*` | `hairline-0.5.1/` contains the JavaScript package |

Paths without a prefix in this table are relative to the toolchain root. These tools supplement design research and critique. Apply the design responsibilities and approval boundaries above. Astryx and Hairline do not replace `packages/design-system/`. The 21st publishing skills require explicit authorization for external changes.

Other shared families include Spec Kit, Graphify, Superpowers, Ponytail, 100x, EGM, Go engineering and security skills, Expo and EAS guidance, and review tools. Use the discovery links to locate their actual owners. Executables and libraries can have different owners from their guidance. Check `command -v`, `readlink -f` and the package metadata for the installed version. A skill link alone does not establish that an optional CLI, account or service is available.

On the Linux host, the CodeRabbit CLI lives in `toolchain/coderabbit-cli/`, SonarQube CLI in `toolchain/sonarqube-cli/`, and Postman CLI in `toolchain/postman-cli/` under the toolchain root above. The Postman installation has its own npm prefix and lockfile. The existing `~/.local/share/sonarqube-cli` path is a compatibility link to the Sonar installation. The `sonar` and `sonar-scanner` entry points in `~/.local/bin/` are wrappers that load private local configuration. Keep credentials outside the toolchain and repository.

For CodeRabbit updates, use the official installer with `CODERABBIT_INSTALL_DIR` set to the absolute toolchain directory and verify the `coderabbit` and `cr` links afterward. For SonarQube CLI, preserve the supported installation path through the compatibility link and verify it after updates. For Postman, update the pinned package in its isolated npm prefix with lifecycle scripts disabled to avoid modifying agent settings. Verify the version commands and link targets after any update. No scan, cloud upload, login or paid action is implied by installation.

For a fresh temporary Spec Kit workspace shared across agents, use `specify init --here --non-interactive --integration generic --integration-options="--commands-dir .spec-commands"` in an empty directory. The generic integration requires an explicit command directory. Reuse valid working specifications when available. A missing option does not require switching to a host-specific integration.

Project generators retain their qualified versions independently of the latest standalone CLI. In particular, `backend/sqlc-version` owns the sqlc version used by local generation and CI. Update its release checksum in the product workflow and regenerate and verify all bindings when intentionally upgrading it. The shared toolchain may also contain a newer standalone sqlc. Generation rejects a mismatched version before writing outputs.

The locally managed 100x CLI and its skills share `toolchain/100x-engineer-cli/`. The EAS and Firebase CLIs share the isolated npm prefix `toolchain/mobile-cloud-cli/`. Playwright and axe live in `toolchain/browser-tools/` with their pinned package manifest. Browser binaries remain in Playwright's managed browser cache. These installations expose commands through `~/.local/bin/`. Verify the relevant CLI or local synthetic test after updating. Deployment, publishing and account changes still require authorization.

For lightweight-first interactive agent browsing, the shared toolchain also hosts `agent-browser` (`toolchain/agent-browser-0.45.1/`), `lightpanda` (`toolchain/lightpanda-1.0.11/`) and `obscura` (`toolchain/obscura-0.3.0/`, stealth build verified against release SHA-256), exposed through `~/.local/bin/` and routed by the shared `agent-browser-routing` skill (`toolchain/agent-browser-routing/SKILL.md`, linked in `~/.agents/skills/` and `~/.gemini/config/skills/`). Agents start with `agent-browser --engine lightpanda` for fast text/DOM navigation, escalate to `--engine obscura` when Lightpanda lacks required behavior (setting `OBSCURA_ALLOW_PRIVATE_NETWORK=1` only for local development URLs due to Obscura's SSRF guard), and escalate to `--engine chrome --executable-path /usr/bin/google-chrome` when full Chromium compatibility or visual/Arabic/RTL inspection is required (skipping directly to Chrome for visual checks). Never bypass CAPTCHAs or anti-bot challenges. `agent-browser` supplements, and does not replace, Playwright as the designated reproducible Web journey and visual-test framework or `chrome-devtools` MCP for deep debugging.

Run `./dev doctor` from the repository root to check the exact executables used by the development launcher. It checks project versions for Go (including `gofmt` availability and target alignment in the shell `PATH`), pnpm, SQLC and oapi-codegen, and reports optional command discovery separately. A missing workspace OpenAPI generator can be restored with the project’s pnpm install. The command does not install tools, check cloud accounts or verify physical devices. Set the relevant `BTHWANI_*` override to use an alternative executable. A repository identifier such as `golang/go` is not a shell command.

On Linux, Go is exposed at `toolchain/go`, linking to the active `go<version>` directory, with both `go` and `gofmt` linked in `~/.local/bin/` through `toolchain/go/bin/` so upgrades update both entry points together. Air is exposed at `toolchain/air`, which links to its versioned installation. The `scrcpy` command in `~/.local/bin/` links to the versioned installation under the same toolchain root. Graphify is exposed through `~/.local/bin/graphify` and its isolated Python environment in the toolchain root. Verify the targets and run a local smoke test after updating. A physical Android device is needed to verify screen mirroring.

Keep one physical copy per locally owned skill. Resolve links with `readlink -f` and verify the target `SKILL.md` and its resources. Use each host's supported discovery mechanism when it cannot read the shared directory. Some hosts require a new session to discover changes. Verify actual discovery in the affected host before claiming host integration.

Vendor-managed installations, including agent plugin caches and package-manager-owned packages, remain under their managers. Link to them where supported and avoid moving their files or editing their caches. Record exceptions when a host requires a separate installation. Local skill adapters such as `spec-kit` and `security-review` provide guidance for their tools.

When updating a local installation, qualify the version and resources, verify links and command execution, and retain a recoverable previous target until verification succeeds. Update discovery links to the qualified target and remove superseded local copies after checking consumers. Never make a particular agent, model provider or private tool installation a product runtime prerequisite. Product instructions and acceptance remain owned by this repository.

### Change tiers and verification effort

Before dependent work, classify the task by actual effects and record the gate line described in Work and acceptance. Reassess when scope or risk changes. A task is routine only when every routine condition below is true. If the classification is uncertain, use the material tier.

| Tier | Objective scope test | Required approach |
| --- | --- | --- |
| Routine | Documentation typos, formatting, or behavior-preserving code maintenance confined to one owner. It must leave user-visible content and behavior, contracts, persistent data, security, permissions, finance, concurrency, recovery, shared design, and cross-consumer behavior unchanged. A direct focused check must cover the touched code. Every condition must hold. | Read the owning requirements and issue, inspect Git, record the routine scope and focused check in the outcome line, then run the check. Apply Ponytail and relevant Superpowers guidance to code changes. Skip Graphify, Spec Kit, and 100x only when their material triggers are absent. |
| Material | Any user-visible content or behavior change, public/domain/API/SQL contract, persistent data, shared interface, policy, or code change that exceeds every routine-code condition. | Read the owning requirements and current work item. Run Graphify on scoped relevant tracked source before dependent decisions. Use Spec Kit in a temporary workspace, proportionately and with approved specifications where available. Apply Ponytail and relevant Superpowers guidance to coding work, and 100x Engineer to material coding changes. Explicitly record all six tool statuses. Verify affected consumers and acceptance criteria. |
| High risk | Material work involving money, custody, permissions, security boundaries, concurrency, recovery, ambiguous cross-domain contracts, significant architecture, or broad migration impact. | Keep all material gates and add applicable negative, concurrency, failure, recovery, and independent review evidence. Use EGM for significant architectural or cross-domain review. Keep acceptance open while mandatory evidence is missing. |

These tiers preserve product acceptance, security, accessibility, user-effort, integration, and delivery requirements. They scale process and evidence to impact. A gate is skipped only when its documented trigger is absent from the actual scope. Tool unavailability is a blocker or a reason to use an authorized equivalent, never proof that the gate does not apply. Skill guidance informs the work when its responsibility applies. Tool installation, invocation, repeated planning, and evidence recording are required only when the tier or a specific acceptance criterion calls for them.

| Skill family | When to apply |
| --- | --- |
| Spec Kit | Material engineering changes. Use a temporary workspace, proportionate artifacts, and the owning issue for durable acceptance. |
| Graphify | Every material engineering task, including material documentation-only policy changes. Use a disposable copy of scoped relevant tracked code. Do not use external labeling, document/media extraction, hooks, watch, MCP, or database access unless separately authorized and required. Record version, revision, scope, result, and read-only query or explain. |
| Elephant-Goldfish | Mandatory for significant architectural or cross-domain risks needing fresh review. Record findings and decisions, and any limits on authorized independent review. |
| 100x Engineer | Mandatory for material coding changes. Verify affected invariants and failure cases proportionately; record scope, evidence and remaining gaps. |
| Superpowers | Apply relevant debugging, test, planning, review, and verification guidance to every coding task. One integrated application is sufficient. Routine work does not require a separate CLI invocation or repeated planning. |
| Ponytail | Apply simplification guidance during coding. Check existing code and platform capabilities before adding abstractions or dependencies. Do not create a per-task ceremony. |
| Go Engineering | Go API and package design, implementation, testing, performance and operations as affected. |
| Distributed Systems | Concurrency, transactions, message delivery, retries, consistency and recovery. |
| Fintech Skills | Money, ledger invariants, payment lifecycles, idempotency and reconciliation. |
| Security review | Trust boundaries, permissions, sensitive data and material security changes. Use portable review guidance where applicable. |
| SonarQube | Analyze relevant quality, duplication and dependency findings when the qualified analyzer or authorized service is available. |
| CodeRabbit | Review material correctness, security, financial, permission and cross-domain changes when authorized. Reuse a valid review of the same candidate; record unavailable or unauthorized review and any acceptance blocker. |
| Engineering Guardrails | Scope implementation and verify affected behavior with fresh evidence. |
| UI/UX Pro Max, Brand, Design System, Impeccable and Unslop | Apply the mandatory design responsibilities at the triggers above. Verify the rendered journey and record evidence or concrete limitations. |

#### Applying skills during a change
- **Plan outcome.** For material changes, use Spec Kit to connect intended behavior, boundaries, failure cases, implementation tasks, and acceptance checks. Reuse approved specifications and update the owning issue when scope changes.
- **Review design early.** For significant architectural or cross-domain risks, give an authorized fresh-context Goldfish reviewer relevant design, contracts, and acceptance criteria. Resolve findings with the decision owner and record the revision and isolation limits. Keep mandatory independent acceptance open when evidence is missing.
- **Challenge critical behavior.** For material coding changes, use 100x Engineer guidance to identify invariants and representative failures. Verify them at the owning domain and affected consumers. For refunds, include authorization, duplicate requests, and the recorded financial result.
- **Verify through implementation.** Use Superpowers guidance for the debugging, testing, planning, or review activity that applies. Reproduce failures, add tests when they improve confidence, and verify the actual result.

Use one integrated acceptance decision. Record material results and limitations once at the owning issue. An unavailable or unauthorized service does not waive an applicable mandatory acceptance check. Use a qualified authorized alternative only when it meets the same requirement. Do not claim independent review or a passing service check without evidence. Use k6 for measurable performance changes when representative scenarios and objectives apply, with usage reporting disabled. Do not infer journey performance from a local health smoke test. Reuse evidence only while it still covers the candidate and scope.
Shared instructions do not supply a hosted service, independent reviewer, scanner runtime or host-specific tool. In particular, Codex Security scan orchestration and some SonarQube and CodeRabbit operations require their supported runtime or authorized integration. Use a qualified local method where appropriate, and record material limitations and evidence at the owning work item. Follow [delegation and coordination](#delegation-and-coordination) for subagents. Do not enable external data transfer, paid services, hooks or worktrees without applicable authorization. Avoid duplicate reviews of the same revision. Skills cannot override repository authority or acceptance requirements.

## Verification of user effort

Intelligence and low-effort completion are mandatory acceptance criteria for
affected full-stack journeys. Before acceptance, verify the actual workflow
and its domain behavior. Check that authorized context prepopulates the task,
relevant priorities and next actions appear where useful, and avoidable navigation
and repeated entry are removed. Record applicability and evidence for each
criterion. Where a capability has no reliable data or legitimate use, document
the reason and verify the manual path. Exercise missing or stale evidence, denied
actions, confirmation and recovery where applicable. Unmet applicable criteria
or missing evidence block acceptance of the affected journey. A recommendation
display or passing backend test alone does not establish end-to-end acceptance.

For every admitted journey, verify ordinary completion with AI providers
unconfigured and unavailable. Include guidance, authorized defaults, actionable
blockers, result readback and recovery as applicable. For Merchant and Operator
routine work, exercise a single authorized actor across the relevant workspaces
and confirm that handoffs preserve context. Keep required separation of duties
and approvals intact. Record each applicable criterion and evidence in the
owning issue. Acceptance requires all applicable mandatory criteria, including
existing journeys when assessed for delivery. Unverified criteria remain open.

For Order Management and Captain opportunity work, verify a waiting delivery
 from the Operator's prioritized work through area selection, authorized
 dispatch review, result readback and return to the original context. Compare
 the same journey's navigation, re-entry and waiting before and after. Verify
 Captain opportunity aggregates separately from assigned-task tracking.
 Exercise stale presence, missing area data, denied access and uncertain
 assignment results. Historical demand cards alone do not establish live
 coverage. Record applicable evidence in the owning issues.

Assess user effort for every development task before implementation and again
at acceptance. Identify the intended user outcome and affected journeys. For
tasks without a user-facing effect, record the reason and check shared
consumers for indirect effects. For affected journeys, establish the current
or first-use baseline and record clicks or taps, manual fields, navigation,
waiting time and errors where measurable. Compare the same scenario after the
change, including recovery and repeat use where applicable.

Review each interaction for avoidable effort. Remove redundant steps, reuse
authorized context, expose the next permitted action and keep advanced options
available without burdening routine tasks. Verify clear feedback, predictable
navigation, accessibility and a comfortable visual experience in the rendered
application. Explain retained steps that protect consent, money, rights,
privacy or safety. Use no fixed click quota that would bypass these protections.
Unresolved avoidable friction or missing applicable evidence blocks acceptance
of the affected journey. Record the result and remaining gaps in the owning
issue.

Identify which of Customer, Merchant, Captain and Operator consume the affected
behavior. Verify each affected application's rendered task and domain integration
on applicable targets, including shared-contract consumers. Record why an
application or target is unaffected or not applicable when relevant. Operator
evidence cannot substitute for Customer, Merchant or Captain evidence. Include
role-specific usability and safety, particularly Captain interaction while
driving. Staffing assumptions do not determine acceptance.

Distinguish implemented source, a passing scoped test, an integrated journey, accepted applicable criteria and production readiness. Record which level the evidence supports. Production readiness includes the separate applicable release and operational approvals.

Record each material acceptance result with its source revision, affected role and scenario, environment, observed result, and remaining limits. Identify uncommitted source changes when evidence was collected from a working tree. Reuse evidence only when its source and relevant inputs still apply. A project status or closed issue with a not-planned reason does not establish product acceptance.

For material journey changes, compare the affected task with its existing baseline or a documented first-use path. Record meaningful user actions, required manual fields, navigation, completion time where measurable, and errors or recovery steps. Verify the actual rendered journey with authorized synthetic accounts, including relevant roles, accessibility, stale context and failures. Explain trade-offs when a confirmation or additional step protects a consequential action. Record evidence and remaining gaps at the owning work item. Do not claim a reduction from screen counts alone.

## Design verification
For material design work, create a screen-and-state coverage register in the owning issue before approval. Enumerate every affected route, screen, reusable control and relevant state across the affected applications and targets. Record the complete flow from entry and orientation through decisions, actions, handoffs, completion and recovery, including return context. For each screen, record the user task and primary action, information hierarchy, applicable data and freshness, chart-or-no-chart decision and rationale, motion-or-static decision and rationale, each control's behavior and feedback, and applicable loading/empty/error/denied/offline/retry states. Mark non-applicable states with a reason. Record responsive, theme, RTL, accessibility and recovery requirements. Link implementation and actual rendered evidence per row. Coverage is complete only when every in-scope row has a decision and evidence or an explicitly owned exclusion with a reason. A tool run, mockup, screenshot or passing component test alone does not complete a row.
Use distinct review lenses for product/task fit, interaction and user effort, visual craft and brand, data visualization and truthful semantics, accessibility and inclusive Arabic/RTL use, and engineering/performance/recovery. A lens is a distinct assessment responsibility, not a requirement for a separate person when staffing or host limits prevent that. UI/UX Pro Max, Brand, Design System, Impeccable, Unslop and applicable automated checks contribute evidence in their owned roles; the design owner synthesizes one coherent decision and resolves conflicting advice. Record a compact lens-to-evidence mapping in the issue, along with tools and scoped inputs. Do not count repeated or generic tool output as independent expertise. Review the running interface, not only source or generated critique. Resolve all critical/high-severity findings before acceptance. Classify critical impact when a defect can cause severe harm, unauthorized effects or core journey failure; classify high impact when it blocks a key task or materially harms accessibility, correctness, trust or recovery. Medium and low issues may be accepted only with a recorded impact, owner and reason; create a follow-up issue only when the deferred work remains actionable. Re-review changed surfaces and verify the complete affected journey.
### Design expert council protocol
Before implementation, the design owner prepares one bounded review brief for the affected journey and screens, with users, task outcomes, product constraints, existing decisions, reference evidence, target platforms, data semantics and acceptance needs. Council review applies to every new or materially changed user flow, screen, shared or consequential control, and interaction pattern. Routine changes that do not affect user decisions or behavior reuse the accepted design and coverage evidence. Run distinct specialist first-pass reviews against the same brief before sharing other reviewers' conclusions. Each reviewer returns concrete findings by severity, proposed changes, expected user benefit, trade-offs and evidence needed. Use these standing lenses: product strategy and role outcomes; user research; interaction design and cognitive effort; content design, terminology and localization; visual/brand direction; information architecture and end-to-end flow; data visualization and truthful semantics; accessibility, Arabic/RTL and inclusive use; and engineering, performance, privacy, permissions and recovery. Combine lenses or add a specialist when a responsibility warrants it. The team is a review protocol, not a claim that a fixed number of real people participated.
Then hold a cross-critique pass. Each lens examines the proposals for another lens, identifies conflicts and missed constraints, and can revise its recommendation. The design owner chairs synthesis, records accepted and rejected proposals with reasons, resolves design recommendations within approved product, architecture and security constraints, and publishes one coherent design direction and decision record in the owning issue. The design owner cannot override those authorities. Escalate a decision to its responsible product, architecture, security, privacy or domain owner when it changes an approved requirement, boundary or safeguard. Unresolved critical or high-impact disagreement blocks implementation approval. Do not average incompatible recommendations or use majority vote where evidence or safety resolves the question.
After implementation, present the actual rendered flow and interaction states to the same lenses for a verification pass. Capture findings against the relevant coverage-register row, refine the work, and repeat review for materially changed surfaces until mandatory acceptance is met. Distinguish separate people, separate agents, separate tool outputs and multiple perspectives from one model. Never label correlated or same-context opinions independent. If a specialist or independent reviewer is unavailable, record the missing perspective and limit the acceptance claim. Council review supplements direct user research and rendered journey testing, and does not replace either.
Define “100%” for design governance as complete coverage of the agreed in-scope surfaces, states, controls and mandatory checks. It is not a guarantee of perfect design or a substitute for user evidence. Never claim universal coverage across applications or targets from a partial sample. Keep the register and current gaps in the owning issue, not a parallel design tracker.

Apply the selected [design system](ARCHITECTURE.md#design-system) before building affected screens: audit relevant existing and open-source assets, adopt/adapt/compose designated components, define necessary semantic tokens and interaction patterns, and implement only uncovered justified behavior. Establish an executable representative UI slice alongside the first affected product journey, not a separate exhaustive upfront redesign. For material UI/UX work identify relevant reference journeys or patterns and what is retained, adapted, improved or newly designed; record decision-relevant provenance, rights and rationale at existing owners. Compare actual rendered and interactive behavior with qualified references and expected product outcomes. Functional correctness, green builds, attractive mockups and existing screenshot baselines alone do not establish acceptance. Resolve material visual, usability, navigation, motion, accessibility and performance defects in affected scope; do not preserve a weak visual baseline merely because it worked. Before admitting exact React Native/Ant Design/Expo and specialized UI dependencies verify supported versions, rights, actual peer graph and clean build. Exercise applicable Web targets and Operator Web during local development, and affected Android/iOS targets during final platform qualification or a necessary earlier native investigation. Cover representative Arabic text and mixed-direction content, system/light/dark, responsive widths, larger text, touch/keyboard/focus and screen-reader interaction, forms/errors, overlay/keyboard/safe-area behavior, long lists and tables where relevant, and native permission/system UI. Check WCAG 2.2 AA on admitted Web scope with automated and manual tests; native accessibility is tested separately during platform qualification. A library accessibility claim is not product evidence.

Verify actual local token/theme propagation through workspace sources, rendered behavior after edits, startup/render/scroll performance and bundle cost on the affected local target, and native memory and device performance during platform qualification; no unsupported performance ranking or device parity. Inspect role-appropriate visual hierarchy, typography, color/status contrast, spacing, density, imagery, responsive composition, navigation and recovery; exercise affected motion timing, feedback, gesture interruption, reduced motion and stable layout. Measure applicable interaction latency, frame pacing/jank and resource cost on representative targets, not a universal frame-rate guarantee. Include actual visual and interactive inspection alongside reproducible tests; distinguish observed targets and limitations. Add reproducible visual regression baselines and interaction/accessibility tests at actual component and journey owners with a qualified preview/test tool (for example Playwright for Web and appropriate native device checks). Normalize fonts, viewport, locale, theme, time and synthetic data where needed; do not mask real regressions or approve snapshot changes automatically. Check token mappings and detect unjustified raw visual literals, competing primitives and duplicate theme authorities using proportionate native lint/review; allow legitimate geometry, media or platform exceptions. Reuse qualified visual assets with provenance. Preserve accessibility and behavior as the design evolves, and record actual device/platform limitations and unresolved failures. Do not claim full coverage before real components and journeys exist.

## Git, security and delivery

### Lightweight CI

Every ready pull request receives the Product gate and the independent documentation
check. Product selects jobs from changed paths, including both sides of moves.
Unknown inputs and shared CI configuration select all scopes. Drafts defer
Product verification until ready. Main pushes and merge groups run all scopes.

Pull requests run affected backend checks, isolated PostgreSQL migration,
replay, restore and generated SQL checks, or frontend unit checks and typechecking as selected. Web exports run
on full main, merge-group and manual verification. A partial manual run does not
satisfy the Product gate. Database application and interactive journeys remain
local acceptance work when affected. The database job provisions a disposable
loopback-only PostgreSQL container and removes it after verification. Run
`python3 -B tools/verify-database.py` locally with Docker and Go available.
Run `SQLC=/path/to/sqlc python3 -B tools/generate-sqlc.py --check` to compare
generated bindings without changing sources. CI does not deploy.
OpenAPI contract and generated-binding changes select a separate CI job that
checks both Go and TypeScript outputs. Run
`python3 -B tools/check-openapi-bindings.py` locally after installing the
locked workspace dependencies and oapi-codegen v2.9.0. The default local
executable is `~/.local/share/bthwani/toolchain/oapi-codegen-2.9.0/oapi-codegen`.
Provision it with `GOBIN="$HOME/.local/share/bthwani/toolchain/oapi-codegen-2.9.0" go install github.com/oapi-codegen/oapi-codegen/v2/cmd/oapi-codegen@v2.9.0`
using the project Go version. `OAPI` and `TS_OPENAPI` can select qualified
executables explicitly.
Local affected checks also select the isolated database verification for migration,
database verifier, migration executor and SQL fixture changes. SQL source and
generator changes select the generated binding comparison. These checks require
Docker for PostgreSQL and the qualified sqlc executable respectively.

Develop continuously in the actual local product sources. Choose or reuse a branch according to the work; no fixed name, lifetime, task count, branch-per-task or mandatory branch retirement cycle. Keep main as the protected integration source. Synchronize with current main when needed, preserving unique work. Retire branches or worktrees only when no longer useful, all unique work is preserved or abandonment authorized, and no active dependent, writer or protected state remains.

Keep continuous local development and verification, mandatory local commits for completed outcomes, authorized pushes and pull requests as separate activities. Edit, run, test, correct and improve locally without requiring a commit for each edit. Commit every completed, verified outcome before switching work or handing off. Push each verified outcome commit to the active work branch under the authorization below. Open pull requests only with the required approval. Do not run `gh pr create` as a routine post-task step. Continue related ready work on the active work branch rather than stopping after a single small slice; combine related tasks and improvements adaptively when this improves the overall result, without any fixed batch size, schedule, compulsory delivery cycle or obligation to integrate each eligible increment immediately. Do not accumulate incompatible, unsafe or unnecessarily divergent work. Choose the scope and timing of integration by actual value, dependencies, readiness and risk; keep the live loop moving.

**Local commits.** A local commit is mandatory after every completed, verified outcome. Commit coherent recoverable changes before switching to another outcome or handing off. No human approval is required for a local `git commit`. Inspect the exact content to be committed and verify its scope, tests and recoverability. Keep unrelated or unverified changes out of the commit, including changes already staged by others. Push authorization is defined separately below. Local commits do not authorize pull requests, merges, releases or production activation.

**Push authorization.** The owner authorizes automatic normal, non-force pushes after each completed, verified outcome commit to the corresponding active work branch on the GitHub origin. No additional approval or manual CI need is required. Review the outgoing commits and diff, destination, and relevant verification before pushing. Include all local commits required to publish that branch revision, regardless of authorship. Resolve unexpected or unsafe outgoing changes with their owner before publishing. Record the revision and relevant verification in the owning work record when one exists. This standing authorization does not cover direct pushes to main, other remotes or branches, force pushes, protected setting changes, PR creation or integration. Obtain explicit human approval for pushes outside this scope, naming the exact source and destination. If the owner withdraws this authorization, stop autonomous pushes. Continue local work when a push is outside the authorized scope.

**Human authorization for pull requests and main integration.** Obtain explicit human approval before creating or reopening a pull request, before converting a draft pull request to ready, and before merging any pull request into `main`. Approval must identify the intended action and apply to the current candidate and destination. A commit, push, passing check, prior approval for a different candidate, repository permission, automation setting or silence does not grant approval. After any material candidate change, obtain fresh approval for the affected action. Do not enable auto-merge or merge queues for a candidate unless the human explicitly authorized that integration path. Keep unapproved work on its branch, or as a draft when a pull request already exists. Continue authorized local engineering and verification while approval is pending. Record the approval and its scope in the pull request before acting. This is an explicit human authorization gate in addition to all applicable technical checks, repository protections and owner decisions.

Creating a branch, committing, or pushing to GitHub is independent of opening a pull request and must not automatically be followed by `gh pr create`. Open a native pull request only by an adaptive engineering decision based on readiness, value, impact, dependencies, and risks—when a coherent outcome is ready for valuable integration and applicable local checks pass, or for a demonstrated need for remote verification (including draft PRs). Before opening or updating a PR that includes new SQL migrations or new UI/handler code, verify applicable migration upgrades locally using the isolated synthetic migration path and verify affected direct handlers and browser journeys. Run the migration executor against the relevant supported schema boundary, then read back the affected data and behavior. A fresh rebuild alone does not prove an upgrade. Where the local stream is deliberately rebuilt and no persistent consumer exists, verify fresh application and replay instead under [development data](#development-and-test-data). Update the same PR when its candidate changes. Run the necessary acceptance checks on the exact integration candidate, and never stall or poll waiting on cloud CI (`gh pr checks --watch` or wait loops) while independent local work exists. Merge when all applicable evidence, reviews, decisions and actual protections pass; use native base-freshness enforcement and reverify changes to the candidate. Auto-merge is appropriate only when all remaining gates are enforced by GitHub, including fresh approval where required; otherwise leave it off. Choose the merge method by preservation, traceability and safe synchronization. Use Merge Queue only for demonstrated concurrent integration needs. Verify the integrated result, synchronize safely, and continue on a suitable branch; reuse it if useful. Keep production activation and release separate.

**Local and manual CI selection.** Choose the path with the shortest expected time to reliable evidence. Use focused local checks for edits, previews, debugging and tests with available prerequisites. Compare observed local duration with CI queue, setup and execution time from recent comparable runs when available. Use manual CI for required remote evidence, unavailable local prerequisites or broad checks that benefit from remote execution. Dispatch the smallest sufficient scope on the pushed work branch and confirm the run revision. Continue independent local work while it runs and review available results when useful. Use full verification when acceptance requires it. A push alone does not require a manual CI run, and partial CI does not replace mandatory local or integrated acceptance evidence.

**CI feedback for correction.** On demand, inspect the latest CI run for the PR associated with the active work branch. Read available job results and relevant failure logs, and compare the run revision with the current source. Reproduce applicable failures locally, correct the root cause and run affected checks. For older revisions, establish whether the defect still exists before changing code. If the run is in progress, use available results and continue independent work without polling or waiting. Revisit results when useful to validate a correction or resolve remaining acceptance. Record the run and revision with material findings, and distinguish pending or missing results from passes.

Keep local edits and live preview as the fast development loop. Apply impact-based verification to CI, browser, migration, contract, security and other tooling as well. Push after verified outcome commits under the standing authorization. Do not create a PR or dispatch full CI for each edit. Diagnose failures locally and run affected checks first. For an unchanged CI candidate with a transient infrastructure failure, rerun failed jobs and their dependencies where supported. For changed source, verify the affected scope on the new revision and obtain all applicable mandatory evidence for the exact integration candidate. Use targeted manual scopes for diagnosis when useful; do not skip required jobs, weaken gates or count partial runs as full acceptance. Product checks skip pull requests while they are drafts, including draft updates; converting a draft to ready starts the full affected product verification, and later pushes to a ready PR continue to run it. Main pushes and full manual runs retain complete verification. For targeted cloud verification use the available manual scopes in the product workflow (tooling, backend, database, frontend, typecheck or full) on the actual ref. Partial runs are not full acceptance; retain real runtime prerequisites. Independent jobs run in parallel. The checked-in product workflow owns its available scopes. Run affected browser and HTTP contract verification locally when the qualified tooling is available, and record any missing evidence. Preserve all applicable evidence, including nested reports, from the exact run. The trusted analysis job waits for the actual Sonar quality gate, not merely scanner completion. Keep [same-run artifacts](https://docs.github.com/en/actions/concepts/workflows-and-actions/workflow-artifacts) distinct from dependency caches and use the [native scanner gate](https://docs.sonarsource.com/sonarqube-cloud/analyzing-source-code/analysis-parameters/parameters-not-settable-in-ui) instead of a second scanner or bespoke polling script. Reuse qualified same-run coverage for a final analysis-job rerun. Preserve trusted Sonar PR/main scope and verify backend/database report origin and digests before aggregation; regenerate missing, expired or mismatched evidence. Reuse across runs only after qualifying exact source, inputs, environment, provenance, integrity and applicable context. Prefer reducing needless runs over adding complex caching or orchestration.

Keep code, contracts, governance, configuration and tests on the same delivery path, without a parallel product line. Respect actual branch protections and required checks; no direct main push after bootstrap, force push, bypass, fabricated approval or discard of unpublished work. Do not change protected settings without owner authorization. Use pinned least-privilege GitHub Actions, relevant security scans, no production secrets or automatic deployment. Assess findings against exact revision, exposure and trust boundaries; fix real defects and classify false positives only with sufficient evidence and permissions. Missing, stale or inaccessible analysis is not a pass; never weaken protected checks. Preserve private findings and protected rights; public source does not imply an outbound license.

Verify exact staged changes and affected tests, preserve recovery, verify merged result and actual consumer artifacts. Link exact source, lockfiles, tooling, build inputs, materials/digests and applicable environment to tests and release evidence; test clean reproducible build and independent distribution/update paths when present. No guessed commands or unqualified material provenance. Separate merge, release and production activation. Protect backups, configuration and keys outside public Git; define authorized backup scope, restore target, access, validation and recovery objectives for actual stateful assets. Test clean recovery and applicable upgrade/restore before acceptance and material data changes; rehearse safe rollback or forward recovery respecting immutable effects. No destructive reset of shared or protected data. Do not delete or transfer repositories or change protected settings without authorization. No production environment or cloud spend until owner-approved; core runs with AI disabled.

## First delivery

Start with a real small journey (e.g. identity and scoped Store access as prerequisite to commerce), not a mandatory all-domain phase. Establish minimal executable backend, schema, contract and affected app only when used, then iterate into Merchant-to-published Store, Customer checkout, stock/financial invariants and delivery/ride journeys by readiness. No duplicate storefront. Document current evidence and blockers in owning GitHub work; do not label the initial documentation or passing bootstrap CI as a working product.

## Bootstrap enforcement

The documentation workflow runs `python3 -B tools/check-docs.py`. The checks verify required authority files, UTF-8, nonempty document body, final newline, trailing whitespace, closed fenced code blocks, simple inline local links and ATX heading anchors, and one ownership entry per current backend module. External URLs, general Markdown syntax, semantics and product correctness are outside this small checker; use appropriate native checks/review as needed. This checker does not certify security or completeness. Extend native CI only when actual build units and tests exist. Branch protection, required checks, secret scanning and real review owners must be verified on the new GitHub repository before claiming enforcement.


### Application appearance preview

The Operator appearance editor uses the running web apps at their own origins. Local `*.localhost` origins on the Operator port are resolved automatically. For other deployments, configure the Operator build with `VITE_APPEARANCE_CUSTOMER_URL`, `VITE_APPEARANCE_MERCHANT_URL`, `VITE_APPEARANCE_CAPTAIN_URL` and, if needed, `VITE_APPEARANCE_OPERATOR_URL` as HTTPS origins. Configure each Expo web build with `EXPO_PUBLIC_APPEARANCE_HOST` set to the exact Operator origin. The Operator preview defaults to its own origin and accepts `VITE_APPEARANCE_HOST` when configured. Configure the apps' frame-ancestors policy to permit the Operator origin and avoid conflicting frame headers.

Experience surfaces use synthetic data and do not mount authenticated workspaces. Customer cart and Captain mission interactions remain local. Merchant catalog previews use the current form values. Verify network requests and unchanged published state during interaction. Server authorization remains authoritative for feature-owned writes. Device sizes simulate web viewport dimensions and do not reproduce native device behavior. Banner preview currently edits existing Customer banners with the fields supported by the content API.

Verify the running preview, draft isolation, viewport and app selection in the affected Web applications using synthetic Operator credentials.
