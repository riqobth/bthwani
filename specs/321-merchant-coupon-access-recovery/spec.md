# Merchant coupon access recovery

Owners [#53](https://github.com/riqobth/bthwani/issues/53),
[#85](https://github.com/riqobth/bthwani/issues/85), and
[#58](https://github.com/riqobth/bthwani/issues/58).

## Outcome

A Merchant opening Store coupon management sees data and can act only after
a successful read for the current account, Store and active section. A denied
or unavailable read removes previous coupon details and blocks changes. When
access is restored, refreshing loads the current authorized state.

## Boundaries

- Promotions retains ownership of Store grants, coupon validation, revisions
  and writes. Client state is a presentation guard and grants no access.
- Delayed reads and command responses from an earlier scope cannot update the
  current view. Switching Store, account or section invalidates earlier work.
- Create, state and schedule changes use the existing owner operations. After
  a command, a fresh authorized read establishes current state. Lost responses
  never trigger automatic resubmission. A revision conflict shows current data
  and requires a new user decision.
- If readback fails, hide coupon data and require a successful refresh before
  further changes. Existing unrelated marketing capabilities are out of scope.

## Acceptance

- Hold an authorized read, revoke the real synthetic Store grant, reopen the
  section and release the old response. No coupon details or actions reappear.
- Hold a committed state response across revocation and navigation. No stale
  response is applied or write repeated. Restore the grant and read the
  committed state.
- Lose a state response after commit. Read the current state without another
  command. Preserve existing lost-create, lost-schedule and conflict journeys.
- Delay dispatch across leaving and reopening coupon management. When the
  original command completes, the reopened same-session Store view performs
  a fresh authorized read without resubmitting the command.
- Verify Merchant types and Web, and the existing real HTTP, PostgreSQL and
  identity-backed browser journey. Record any remaining acceptance separately.
