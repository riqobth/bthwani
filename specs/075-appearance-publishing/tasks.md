# Tasks

- [x] Implement versioned application and Store appearance owners.
- [x] Connect Operator and Merchant editors and shared renderers.
- [x] Add contract, database and client checks.
- [x] Verify application publication and recovery in Chrome, including Customer and Captain rendering and Merchant personal appearance.
- [x] Verify Merchant Store submission, Operator publication and restoration, and Customer rendering in Chrome.
- [ ] Complete native device acceptance on the exact candidate.

## Web evidence
The synthetic local preview was exercised with Google Chrome 159.0.8154.58 and its sandbox enabled. The application journey and Store journey scripts passed. The Store journey also verifies that restoration creates a new publication revision. Native behavior requires separate device evidence.

Android preview inspection found and corrected wrapping in the Customer bottom navigation. The refreshed device view showed the full labels on one line. This covers the observed navigation layout only.

## Embedded isolation correction
- [x] Reproduce the hidden live Merchant workspace in an actual embedded browser; the login label was found despite the synthetic experience being shown.
- [x] Select synthetic experience or live router stack at the Merchant and Captain entry points; preserve normal routes.
- [x] Qualify all four actual embedded Web builds: interaction, absence of login controls and mutation requests; verify the exact parent/origin listener and disposal unit tests.
- [x] Exercise ordinary account security, mission history, cash retention, scoped stock counts and Merchant agreement journeys after rebuilding the affected applications.
- [ ] Hosted acceptance and applicable exact-candidate reviews; native/production acceptance remains separate.

Consistency: the isolation requirement maps to `apps/{merchant,captain}/src/app/_layout.tsx`, the existing Customer/Operator preview boundaries, `tests/journeys/application-appearance/embedded-browser.cjs`, and the shared appearance-preview tests. No live route, API or data owner is replaced. The embedded fixture proved four role interactions and zero writes; the focused live regression pack proved 108 checks.

## Optional Store section ordering
- [x] Extend the appearance contract and forward migration with a bounded permutation, preserving legacy values and existing color policy.
- [x] Add accessible ordering controls to Merchant and Operator, with isolated draft and published previews.
- [x] Render published ordering in the shared Customer Store experience and reuse campaign and bundle surfaces in synthetic previews.
- [x] Verify authorization, revisions, publication, restoration, legacy color values and real published section ordering.
- [x] Exercise Merchant preview interaction and Operator unsaved-draft gating in Chrome.
- [ ] Native device acceptance and independent exact-candidate review remain outstanding.

The isolated migration qualification passed 558 checks. The focused Chrome qualification passed 25 checks. The live source check and affected Web builds passed.

## Merchant catalogue preview refinement

- [x] Connect the appearance preview to available Merchant offers and preserve local preview interactions.
- [x] Add catalogue loading, failure and retry states without resetting the appearance draft.
- [x] Verify multi-offer preview interaction with a valid synthetic Merchant session.

## Global editor and draft recovery

- [x] Expose the revisioned global Store appearance editor and synthetic preview.
- [x] Preserve Merchant and Operator appearance drafts through conflict recovery.
- [x] Verify scoped synthetic Chrome component interaction and publication confirmation.
- [x] Run the authenticated global editor publication and restoration journey on a disposable profile.

## Personal appearance recovery
- [x] Preserve the attempted personal color or reset through conflict and uncertain writes.
- [x] Verify readback before offering explicit recovery or discarding the choice.
- [x] Exercise conflict, recovery, uncertain successful write and reset in a synthetic Merchant Web component.

The isolated Store appearance qualification passed 27 runtime checks and the Merchant, Operator and Customer browser journeys, including global publication and restoration, personal conflict recovery and media recovery. The disposable containers and volumes were removed.

The isolated qualification was repeated with two scoped offers, local favorites and cart interactions in the Merchant preview. All 28 runtime checks passed.
