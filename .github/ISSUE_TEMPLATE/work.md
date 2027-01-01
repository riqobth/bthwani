---
name: BTHWANI work issue
about: Track a product or engineering outcome and its acceptance evidence
---

## Outcome and owner

Describe the usable outcome, owning domain and affected journeys.

## Acceptance criteria

List the observable behavior, dependencies and required evidence.

## Tier and gate record

For each coherent outcome, add one concise line to this issue before dependent work and reuse it across related steps. For material work, list Ponytail, 100x Engineer, Superpowers, Spec Kit, Graphify, and EGM with `used`, `N/A(reason)`, or `blocked(fallback)` status. Include scope/acceptance and focused results. Reassess when scope or risk changes, and update the same line with acceptance evidence.

For settings or rule changes, record the kind, responsible domain, scope, write authority and affected enforcement points under [platform policy ownership](https://github.com/riqobth/bthwani/blob/main/docs/ARCHITECTURE.md#platform-policy-ownership). Name the owner and affected domains for shared rules.

## Structural review

Follow the [issue acceptance policy](https://github.com/riqobth/bthwani/blob/main/docs/DEVELOPMENT.md#work-and-acceptance). Complete applicable items during execution. Record a reason for any item that does not apply.

- [ ] Trace the responsible files, data, contracts, consumers and checks.
- [ ] Review duplication, gaps, contradictions and file placement.
- [ ] Identify the root cause of any proven structural defect.
- [ ] Rebuild defective responsibilities where required and verify the replacement.
- [ ] Check affected code, files, directories, dependencies, configuration, tests and guidance for obsolete paths. Verify consumers and recovery, remove proven unused paths, and record evidence or the reason for retention.
- [ ] Handle disposable test data under the [development data policy](https://github.com/riqobth/bthwani/blob/main/docs/DEVELOPMENT.md#development-and-test-data).
- [ ] Verify affected database, API and application journeys as applicable.
- [ ] Record acceptance evidence, remaining gaps and the next action in this issue.
- [ ] Satisfy all applicable mandatory acceptance criteria before closure.
