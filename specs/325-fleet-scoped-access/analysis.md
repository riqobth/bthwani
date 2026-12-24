# Consistency and reference decision

The Fleet page mounts ordinary vehicle work alongside registry review and
assignment controls. The registry and assignment panels previously treated
any 403 as global revocation. Migrations 00277 and 00278 require independent
grants for registry review, assignment activation, document review, policy
publication and safety. A normal Operator need not possess those grants.
The existing session hook correctly owns global denial when the account is
actually revoked.

Keep the Fulfillment authorization and session authority. Scope the UI
denial to the affected resource, verify account status through the existing
profile, and retain global handling for confirmed revocation and 401.
Independent resource reads preserve their respective controls. The safety
lookup establishes the safety grant before exposing hold mutations, which
still recheck authority on the server. An unsuccessful profile read leaves
the account status unconfirmed and the denied resource cleared.

The Fleetbase-derived revision and inspected paths recorded in
[registry analysis](../312-vehicle-registry/analysis.md) separate vehicle,
inspection and driver assignment. This comparison informs resource
separation. BTHWANI's explicit grants remain authoritative. A new universal
Fleet permission or a blanket suppression of 403 would lose the existing
separation. No reference code or production grants are imported.

Search and direct navigation sufficed for the two panels and their SQL
owners, so Graphify extraction was unnecessary. Spec Kit 1.5.1 was checked and
the existing specification conventions were reused. A focused permission
check and mutation run cover the account decision. Browser qualification
covers the rendered resource boundaries and session behavior. The TypeScript
check alone cannot establish browser behavior.

## Verification

Operator type checking passed in 2.17 seconds. The focused account check
passed 3 tests in 0.18 seconds using
`node --experimental-strip-types --test apps/operator/src/features/fleet/fleet-scoped-access.test.cjs`.
The isolated 100x mutation run on executable lines 8–12 caught 12 of 12
mutations in 1.60 seconds. A prior unrestricted sample caught 7 of 15. The
eight survivors changed only the erased TypeScript type union. The mutation
result covers account classification and does not prove component behavior.
The [red evidence](../../verify/red/fleet-scoped-account.txt) and
[mutation report](../../verify/mutation/fleet-scoped-account.txt) record the
bounded check. Browser acceptance is recorded separately below.

The focused real Chrome journey passed three consecutive isolated runs after
the registry refresh control received a stable Arabic accessible name. A
loading icon could otherwise enter the control's accessible name during its
leave animation, preventing the exact-name action from finding it. The
regression holds a real registry read and checks the control's name while it
is loading. The final run also ended the Operator's real session in another
tab and verified that a Fleet refresh returned 401 and restored sign-in.
Each run passed 29 HTTP/browser checks and verified cleanup. The final result
is recorded in `/tmp/bthwani-registry-session-final2.log`. The optional
registry Postman checks were not run in this browser qualification.

The scoped outcome and remaining Fleet and identity work were recorded in
#55, #53 and #85. The broader dispatch, policy and native qualification
requirements remain open.
