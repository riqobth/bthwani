# Response validation and historical qualification

The Finance HTTP boundary previously accepted any JSON object containing a
status field. It now validates the exact authorized projection, binds order
and item IDs, checks balanced amounts and distinct journal entries, and binds
a write receipt to the original request, reason and evidence version.
Malformed or mismatched results fail closed as unavailable. A retry retains
the original financial command.

The focused historical runner had pinned migration 215 while calling a
marketplace-consent endpoint introduced in migration 240. It now creates
the settled, inspected order using the domain functions present at the
pinned version, upgrades the same database, compares the original order,
items, terms, inspection, journal and postings, obtains explicit current
consent, then exercises the current HTTP and browser journey. Foreign and
unauthenticated consent attempts are denied.

The full historical run passed 39 checks with Chrome. The latest-schema
batch passed 66 checks across full, partial and multiline refunds. Both
paths exercise authorization, concurrent replay, balanced postings, role
readback and API restart. The focused runs did not invoke Postman.
