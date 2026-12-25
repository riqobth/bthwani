# Tasks

- [x] Retain the owner-backed analytics definitions and ranked Store actions.
- [x] Add an Operator-authorized published Store directory and validate its client projection.
- [x] Route live counts to the corresponding published, pending, active, open and unsettled views.
- [x] Verify the five actions, access denial, readback and recovery in the integrated journey.


The isolated Operator Chrome/API journey passed 13 harness checks in 23.37 s
including Postman and excluding cleanup. Postman 1.83.0 passed 3 saved requests
and 12 assertions against the live disposable API. The journey checked all five
actions, direct-only publication, suspended-Operator denial and preservation of
an unsent support reply. Cleanup was verified.

Operator Web export, canonical OpenAPI validation, generated SQL/HTTP bindings,
Go tests, affected typechecks, live and fast checks passed. The bounded 100x
destination check caught 18 of 20 sampled mutations. The two survivors changed
TypeScript-only union members erased at runtime, and affected typechecks cover
their consumers. No schema migration or financial behavior changed.
