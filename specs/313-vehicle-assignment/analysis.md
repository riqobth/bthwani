# Assignment design review

## Findings

The current Store fence in 00251 only covers Store deliveries. Ride 00203 and
parcel 00198 accept independently. Legacy holds in 00176 identify a Captain,
while registry 00277 identifies a provisional physical vehicle. None proves
which vehicle served a historical task. A selection is a preference and
cannot authorize dispatch. Legacy vehicle review, registry review and document
review remain independent.

The main safety risk is partial cutover. A new registry path and an old
accept path could otherwise assign the same Captain concurrently. Coordinate
all new acceptance paths at one activation fence and retain a shared Captain
constraint across service boundaries. Existing tasks remain recoverable.
Unknown legacy identity must block new assignment until authorized resolution
or the applicable original obligation ends. Do not infer identity from plates.

The next risk is a change between offer and acceptance. Bind targeted offers
to the selected vehicle and revisions, and require the same explicit binding
on claim and acceptance. Recheck under lock. A mismatch requires a fresh
offer or confirmation. Never release on a parcel exception or a client timeout.

## Alternatives

A single mutable vehicle per Captain cannot represent shared or historical
identity. Independent per-service locks cannot prevent cross-service conflicts.
A global automatic conversion from legacy rows would invent physical identity.
A private shared reservation with service-owned transitions preserves existing
consent and financial authority while allowing separate policy publication.

## Review limits

This is a fresh-context design review of the local source and proposed
contracts. It does not establish implementation, runtime lock behavior,
policy approval or acceptance. Test lock ordering with actual concurrent
transactions, including legacy writes and hold placement. The policy schema
and vehicle-bound evidence remain service-specific decisions. The owner must
authorize production grants, activation and unresolved legal or commercial
terms. No default matrix is assumed.

## Reference decision

Reuse the BTHWANI registry and existing transition owners. The Fleetbase and
Fleet-Ops revisions and paths in the [registry analysis](../312-vehicle-registry/analysis.md)
support separate vehicle and inspection identities. Their matching rules
cannot establish BTHWANI's custody or financial decisions. Adapt the separation
and implement the shared reservation in Fulfillment. No external code is
imported. Recheck the reference only if the decision or source assumptions
change.
