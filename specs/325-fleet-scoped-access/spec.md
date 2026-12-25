# Fleet Operator scoped access

Owners [#55](https://github.com/riqobth/bthwani/issues/55) and
[#2](https://github.com/riqobth/bthwani/issues/2).

## Outcome

An active Operator can use ordinary Fleet work even when they lack a separately
provisioned vehicle review, assignment, document, policy or safety grant.
An authorized reviewer can use the corresponding controls. A revoked Operator
or expired session cannot retain the console.

## Requirements

1. Keep the existing server authorization for each Fleet authority. A 403
   from a scoped operation clears that authority's data and controls. Check
   the current account before treating it as global Operator revocation.
2. Keep independently authorized Fleet resources available. A successful
   profile check leaves the session active. A profile confirming revocation
   denies the console, and a 401 ends the session. An unavailable profile
   cannot establish revocation.
3. Expose review, activation and policy controls only after their respective
   authorized reads. Require a successful safety lookup for the selected
   vehicle before offering hold actions. Recheck authority on every server
   operation. Clear previously loaded data and actions on denial.
4. Preserve scoped recovery and do not grant any permission from the UI.
   Ordinary Fleet reads, decisions and existing historical data remain
   governed by their existing owners.

## Acceptance

Exercise the real Fleet page with active Operators lacking the separate
scopes, scoped grants, revoked grants, a revoked Operator and an expired
session. Verify ordinary Fleet remains usable after a scoped denial, denied
data and actions disappear, and authorized controls remain usable. Check
Operator types and account-confirmation failure behavior. Browser evidence
uses synthetic identities and grants.
