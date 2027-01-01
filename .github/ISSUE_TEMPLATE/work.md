---
name: BTHWANI work issue
about: Track a product or engineering outcome and its acceptance evidence
---

## Outcome and owner

Describe the usable outcome, owning domain and affected journeys.

## Acceptance criteria

List the observable behavior, dependencies and required evidence.

## Tier and gate record

Use the [canonical risk-based verification policy](https://github.com/riqobth/bthwani/blob/main/docs/DEVELOPMENT.md#risk-based-verification-and-tool-triggers). Add one line per coherent outcome, reuse it across related steps, and update results at acceptance. Material outcomes list Ponytail, 100x Engineer, Superpowers, Spec Kit, Graphify, and EGM with `used`, `N/A(reason)`, or `blocked(fallback)` status.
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
