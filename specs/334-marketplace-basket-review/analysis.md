# Consistency and verification

The Catalogue owns public visibility, GTIN matching and current offers.
Customer retains the original basket and reviews any subsequent checkout.
The review reports a full merchandise subtotal only for complete matches.
Unknown delivery and discount amounts are excluded. An explicit zero price
remains a valid price. The legacy complete-only endpoint uses the same owner
result through an adapter.

The design review identified two risks, private offers influencing pagination
and duplicate identifiers being selected automatically. Candidate Stores are
selected through the public offer projection, and ambiguous identities remain
unresolved. No reference code was imported. The host does not authorize fresh
review agents for this task, so the design review was performed in the current
context without a claim of independent review.

Go and client tests cover scope, partial and complete amounts, incompatible
units, insufficient stock, missing evidence and malformed responses. The
isolated PostgreSQL fixtures exercise the legacy contract, consent withdrawal
and historical duplicate identifiers. Local Postman 1.83.0 passed 3 requests and
7 assertions. The real Chromium journey verified failure, retry, partial
results, navigation and responsive widths of 320, 390 and 1100 pixels.

The bounded 100x check caught 6 targeted Go mutations. Its first run exposed
a missing test for absent identity evidence, which was added. No physical
Android device was available. Delivery, discounts, checkout eligibility and
stock reservation remain subject to their respective checkout owners.

The full isolated migration qualification passed 667 checks in 620 seconds.
The expanded historical-duplicate fixture was then run separately against a
fresh migrated PostgreSQL instance, alongside the legacy comparison fixture.
`check:live` and `check:fast` passed. The final focused Chromium run took
3 seconds after the live profile was ready.
