# Reference and consistency analysis

Owner: [#91](https://github.com/riqobth/bthwani/issues/91).

## Boundaries

Per [#91](https://github.com/riqobth/bthwani/issues/91), assisted global shopping
is kept independently governed from parcel transport (`logistics/parcels`) and
normal Store checkout (`commerce`). Existing Finance custody/settlement and
Fulfillment local assignment owners are reused at their proper lifecycle
boundaries rather than duplicated.

## Current status

Request creation, itemized quote review, purchase evidence reconciliation,
hub intake and grouped local delivery are integrated. Financial posting awaits
approved terms and provider authority. No real external purchases, FX providers
or commercial terms are authorized in this scope.

## Current verification

Migration 294 serializes quote issue and acceptance on the request and accepts
only the latest unexpired quote. Runtime-role tests cover foreign access,
replaced quotes and stale cancellation. Customer response contract tests cover
the list projection. Fulfillment-owned grouped
custody and financial settlement remain open. No external purchases are activated.

### Request creation recovery

Migration 296 requires a nonzero customer-scoped creation key. Repeating the
same command returns the current durable request state, including after a
state transition. Reusing the key with changed input conflicts. The unkeyed
runtime write is revoked and historical requests remain unchanged.

The isolated PostgreSQL runtime-role fixture and concurrent-session checks
passed for identical and conflicting retries. Go handler tests cover missing
keys and conflicts.

### Quote review and consent

Migration 297 exposes a scoped quote projection, requires a delivery estimate,
serializes quote revisions and accepts only the current unexpired quote. It
removes runtime access to the legacy purchase and assignment shortcuts. Quotes
created before this migration without an estimate require a replacement before
acceptance. Customer and Operator Web recover lost responses by reading the
durable request. The Operator must attest to reviewing availability and costs.

The isolated authenticated HTTP, Postman and Chrome qualification passed with
synthetic data. The final run took 25.52 seconds, with 23 journey checks and 10 saved
Postman cases containing 31 assertions. Chrome exercised lost responses on
creation, quote issue and acceptance. Native device acceptance and the hub,
grouped custody and settlement journeys remain pending.

### Purchase intent and reconciliation

Migration 298 binds each purchase attempt to the accepted current quote and
command, preserves immutable outcome events and blocks another attempt while
the result is unknown. A verified failure permits a new attempt or a new quote
requiring fresh consent. Historical attempts without a bound intent cannot
be resolved through the runtime API. Operator Web records reviewed evidence and
recovers lost responses. It does not execute purchases or payments.

The isolated runtime-role and concurrent-session checks passed. Authenticated
HTTP, Chrome and 17 saved Postman cases with 56 assertions passed using synthetic
data in 28.30 seconds. Chrome covered lost intent and unknown-outcome responses,
followed by reconciliation. Hub receipt, grouped custody, settlement and native
acceptance remain pending.

### Delivery destination and ownership

Migration 299 captures a saved address revision or one-time address in the
request transaction. It binds new quotes to the captured destination and
checks current service eligibility at issue, consent and purchase. Replays
retain the original snapshot after address edits or deletion. Historical
requests can attach a destination before purchase and must receive a new quote.
Customer reads the full snapshot. Sourcing reads city and area only.

Fresh design reviews identified the need for a snapshot and a separate
Fulfillment custody mapping. The existing Store delivery foreign key cannot
represent shopping groups. The unused Go lifecycle implementation was removed
because it duplicated SQL rules and allowed transitions without the durable
purchase and destination fences.

The isolated PostgreSQL fixture and concurrent sessions passed for scoped
reads, address edits and deletion, competing attachments, stale consent and
inactive areas. Authenticated HTTP, 17 Postman cases with 56 assertions, and
Chrome passed 40 journey checks in 35.20 seconds. Chrome covered a lost
creation response, saved and one-time addresses, and a lost attachment response.
Customer and Operator Web builds and `check:live` passed. The 100x verification
check detected a seeded invalid latitude in a disposable backend copy.
Native devices, hub receipt, grouped custody and financial settlement remain open.

### Hub receipt

Migration 300 binds a receipt to the confirmed purchase attempt and its
confirmation event. A dedicated hub grant controls the queue and write.
The write locks the grant and request, replays identical input, and rejects
changed evidence or another actor. Historical receipts remain readable without
claiming a verified purchase. The hub queue exposes the reference and verification
status without the Customer's address. Operator Web recovers a lost response
from the durable receipt; Customer tracking shows the stage.

The current migration chain and runtime-role fixture passed in isolated
PostgreSQL. Concurrent sessions verified identical replay, conflicting evidence,
and grant revocation waiting for the receipt transaction. Authenticated HTTP,
22 Postman cases with 71 assertions, and Chrome passed 48 journey checks.
The Chrome run interrupted the receipt response after commit. The journey log
spanned 31.02 seconds. Customer and Operator Web builds and `check:live` passed.
The 100x check caught a seeded empty condition in a disposable backend copy.
No external purchase was executed. Grouped custody, settlement and native
device acceptance remain open.

### Vehicle eligibility and grouped distribution design

Migration 301 adds an unpublished shopping policy to the existing vehicle
authority. Store, ride and parcel retain their activation prerequisite.
Document submission and review now serialize with eligibility, and only the
latest document for each binding can establish it. The Operator editor
preserves published rules and requires review before publication; a lost
response reads the current version. Captain sees the shopping policy.

The isolated runtime-role fixture and concurrent PostgreSQL sessions cover
publication, superseded documents, revocation and competing reservations.
The complete migration qualification passed 636 checks with the hardened
validator. Client validation rejects malformed and mismatched policy responses.
The 100x client check detected a seeded missing shopping service. Chrome
passed 37 qualification checks, including a lost shopping policy publication
response. Operator and Captain Web builds, `check:live` and `check:fast`
passed. The final Chrome log spans 21.36 seconds. Native device acceptance
remains open.

[Group design](group-design.md) records the Fleetbase comparison, ownership,
legacy reconciliation and the required custody and settlement boundaries.
The design originally left group selection, physical delivery and Finance
acceptance open. The current qualification below records the implemented scope.

### Approved sites and end-to-end qualification

Migration 337 requires separately authorized site publication and records each
published revision. The initial Shein, Alibaba and Noon entries remain available
to the authorized Operator for review and activation. Customers see only active
sites, and new requests require a matching HTTPS domain. Withdrawing a site
blocks new requests while preserving identical retries of existing requests.
The site-free runtime creation path is revoked. A Customer creation checkpoint
binds the selected site and destination to the original retry command.

The isolated site policy fixture and concurrent revocation check passed.
The assisted-shopping HTTP, Postman and Chrome qualification passed 70 checks.
Chrome exercised site publication and withdrawal, the three named site choices,
saved and one-time destinations, quote consent, purchase reconciliation, hub
receipt and recovery after lost responses. Postman passed 22 cases with 71
assertions. The shopping-groups qualification exercises one request from
Customer submission through quote consent, purchase, hub receipt, Operator
assignment, Captain custody and Customer delivery confirmation in Chrome.
The durable readback checks the same request's accepted quote, verified
purchase, hub receipt and Customer proof. A second parcel exercises physical
return. The qualification passed 74 checks, including scoped Finance evidence.
Its Postman collection passed 15 cases with 27 assertions. All purchases and
deliveries used synthetic data. Financial posting
remains blocked pending owner approval of terms and provider authority.

The full isolated migration qualification passed 682 checks, including the
site publication fixture. A separate concurrent revocation check passed.
The permission design was reviewed against the SQL locks, runtime grants,
revision checks, API projections and Web recovery. An independent EGM Goldfish
review was unavailable under the host's delegation restriction. This review
was performed in the current context.
