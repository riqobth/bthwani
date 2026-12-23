# Tasks

- [x] Configure isolated provider recovery and synthetic delivery, and restrict gateway access.
- [x] Connect recovery and password reset to the shared client and affected apps.
- [x] Verify provider challenge failure, replay, isolation and successful sign-in.
- [x] Verify browser journeys and native handoff URL validation. Native device acceptance remains open.
- [x] Review the exact local candidate and record evidence in #53.

## Verification cases

- Browser A signed in while recovering B, concurrent tabs, changed session,
  invalid/expired/reused code and uncertain password response.
- Verify original person and grants remain intact and unrelated sessions cannot
  change credentials. Check provider session revocation behavior explicitly.
- Verify each role origin, CSRF denial, safe return and absence of secrets in
  URLs and persistent state. Confirm unknown-address acknowledgement.

## Qualification

The isolated real-gateway browser journey passed 33 checks in 38.287 seconds
with Chrome for Customer, Merchant, Captain and Operator. It verifies prior
session revocation, account isolation, challenge expiry and replay, and
successful sign-in. The provider revokes other sessions on code verification,
before password entry. The interfaces warn the user before this step.

The four web applications built successfully in 29.0 seconds. Native handoff
URL validation is covered by client tests. Physical native handoff, existing
identity recovery-address backfill, privileged authentication and production
delivery remain unqualified. Existing identities need provider data verification
before rollout.


## Local candidate review

At 3ab25151, a same-context source review checked the fixed provider endpoints, redirect origin and flow validation, one-use tab binding, identity-bound password correction and uncertain-write logout behavior in both renderers. The existing 33-check provider/browser qualification covers the recovery behavior, and the current live and fast checks passed. This review found no additional defect in the inspected paths. Independent review and physical native acceptance remain unverified. Production delivery and existing identity backfill remain unqualified.
