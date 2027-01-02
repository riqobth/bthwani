---
name: BTHWANI work issue
about: Track a product or engineering outcome and its acceptance evidence
---

## Outcome and owner

Describe the usable outcome, owning domain and affected journeys.

## Acceptance criteria

List the observable behavior, dependencies and required evidence.

## Tier and gate record

Use the [canonical risk-based verification policy](https://github.com/riqobth/bthwani/blob/main/docs/DEVELOPMENT.md#risk-based-verification-and-tool-triggers). Record observable acceptance and affected checks for each coherent outcome. Keep focused work concise. For material or high-risk work, record applicable trigger decisions, required tool results, evidence and limitations. Give a reason for plausible triggers that do not apply. Keep acceptance open when mandatory evidence is missing.
For settings or rule changes, record the kind, responsible domain, scope, write authority and affected enforcement points under [platform policy ownership](https://github.com/riqobth/bthwani/blob/main/docs/ARCHITECTURE.md#platform-policy-ownership). Name the owner and affected domains for shared rules.

For material or high-risk work, complete the following before acceptance.

- [ ] Record applicable triggers and reasons for plausible exclusions.
- [ ] Link each required check or guidance decision to its scope, candidate revision, observed result and effect on the work.
- [ ] Identify failed, blocked or stale evidence and permitted equivalents. Keep acceptance open until required gaps are resolved.
- [ ] Verify that review independence and external gate claims match the evidence.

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
