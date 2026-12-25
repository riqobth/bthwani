# Vehicle registry and preference

[#55](https://github.com/riqobth/bthwani/issues/55) owns Fulfillment.
Coordinate [#56](https://github.com/riqobth/bthwani/issues/56) for rides and
[#57](https://github.com/riqobth/bthwani/issues/57) for parcels. Decisions 54,
108 and 109 distinguish the Captain, vehicle, documents and safety decisions.
Decision 49 keeps Store affiliation independent of an assignment.

## Outcome

A Captain can register and manage multiple vehicle records, inspect identity
review and select a verified record as a preference. An authorized Operator
can review an identity using provisioned evidence namespaces, reject it with a
reason, or link a duplicate to its existing canonical record. The Captain
cannot see another Captain's identity or plate. Review and preference are
recorded durably with revisions and replayable commands.

This slice creates a provisional registry and preference only. It grants no
assignment authority, changes no existing task or hold, and creates no new
safety reservation. Slice 313 owns the shared assignment decision, vehicle
holds and reservations, service-specific document policies and cutover across
Store, ride and parcel. Acceptance of those journeys remains outstanding.

## Identity and authorization

1. Each registry entry has a permanent internal ID and immutable Captain
   association. Multiple records may share a plate. Registration starts
   pending. A trusted, provisioned namespace and canonical reference are
   required for review as verified or duplicate. The reference is uppercase
   ASCII alphanumeric. The authority must define stable identifiers within its
   domain. A reviewer must reject unresolved ambiguity across authorities.
2. Once verified, the permanent identity key remains bound even after edits
   or rejection. A different key cannot be assigned to that record. A second
   record with the same key cannot be verified. A reviewer can mark it
   duplicate of the canonical record after checking the same key. Transfer,
   deletion and automatic merging are unavailable in this slice.
3. Identity edits to type, plate or model advance the identity revision,
   return the record to pending and clear its preference. Color edits retain
   identity review. Rejection or duplicate review clears preference. All
   changes use optimistic revisions and record immutable snapshots. Selection
   has its own revision and has no effect on current or future assignments.
4. A current active Captain can write only their own records. An active
   Operator also needs a separately provisioned registry-review grant.
   Reviewer grants and authority namespaces have no runtime self-grant path.
   Commands check current authority before replay. Reusing a request ID for
   different intent fails. An identical retry returns its original result.

## Legacy and recovery

5. Migration imports each existing vehicle as pending with its original
   Captain and legacy revision. It does not promote old verification or invent
   documents, ownership proof or historical task identity. Legacy vehicle
   writes synchronize the imported registry record. New edits to an imported
   record synchronize the old projection. Identity changes preserve the
   permanent key and invalidate the preference. Existing legacy reads, writes,
   holds, document reviews and task transitions remain authoritative.
6. Old holds stay person-bound and are never released by registry actions.
   No current plate proves a historical hold or assignment. Slice 313 must
   reconcile ambiguous history with authorized evidence and retain the old
   block until safe cutover. Existing custody and financial recovery continue
   through their owning transitions. No production grants or legal rules are
   seeded.
7. Registry references are private. Operator review returns the canonical ID
   where applicable. Captain projections always suppress it. Lists use
   descending IDs and bounded cursor pagination. Lost responses can be
   resolved with the identical request ID and payload.

## Acceptance

Verify migration upgrade and synchronization, runtime privileges, scoped
review and revocation, duplicate identity handling, retained keys after edits
and rejection, selection invalidation and replay, pagination and stale writes.
Verify Captain and Operator HTTP and rendered journeys, including useful
recovery and accessibility. Verify existing legacy vehicle, hold and custody
behavior remains available. Record remaining slice 313 acceptance in #55,
#56 and #57 before activation.
