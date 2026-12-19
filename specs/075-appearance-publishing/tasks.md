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
