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
