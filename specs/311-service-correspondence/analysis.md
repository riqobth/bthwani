# Consistency and risk analysis

The request row serializes sends with state transitions. The current identity
and active Operator are checked at each operation. A message key is scoped
to request, actor and role. Exact replay precedes the state check so a
committed send can be recovered after closure. The response binds each
message to its request and omits actor identifiers. A rolling technical
limit of 120 new sends per actor per hour is serialized across requests
and roles. Replay does not consume the limit.

The existing order conversation is the closest BTHWANI implementation.
Fleet-Ops uses order-linked channels and role-specific participants. A
separate channel and membership store would require synchronization with
the current service owner and Operator grants. The request-scoped journal
uses the existing SQL identity and state locks.

The distinct correspondence route avoids an intersection with the existing
lookup by request UUID. An API startup test found the intersection and
passed after the route was corrected. An independent review also found
stale private content on inactive tabs and overlapping polling requests.
The applications now clear and reauthorize private content on return and
serialize polling. Delayed writes cannot clear a later draft.

The full locked migration verifier passed 579 checks in approximately
424 seconds. The isolated enterprise journey passed 51 checks in 82.84
seconds. Postman passed 51 requests and 202 assertions. Authenticated
Customer and Operator Chrome checks covered lost-response replay, denial,
closure, responsive layouts and WCAG 2.2 AA checks. Both web builds passed.
The local live and fast checks passed.

Scoped 100x mutation checks used disposable copies. The final SQL, Go,
client, Customer and Operator runs killed 14, 12, 15, 7 and 6 planted
mutations respectively. Earlier runs exposed missing assertions for
request and role scoping, invalid response projections and the submitted
body. Focused tests were added for these cases. These checks cover the
planted mutations and do not establish exhaustive correctness.

Native device lifecycle behavior and external notifications remain outside
this qualification. Private source was not sent to an external review
service. Retention and deletion remain subject to an owner decision.
