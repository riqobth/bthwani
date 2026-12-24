# Parcel policy

Owner [#57](https://github.com/riqobth/bthwani/issues/57), product decision 106 and the Logistics policy ownership in [Architecture](../../docs/ARCHITECTURE.md).

## Scope

An authorized Operator can publish explicit, versioned parcel limits and allowed return reasons. Customers can read the current policy before requesting a parcel. Captain and Operator return actions use the policy version committed with the parcel. No limits or commercial terms are seeded.

## Requirements

1. A policy specifies allowed item types, size classes, maximum weight in grams and allowed existing return reasons. Publication requires an explicit request ID, expected version and complete values. Versions are immutable and the first publication requires expected version zero.
2. Publication is authorized in Logistics. Repeating the same request ID and intent returns the original version. Changing the intent or publishing against a stale version conflicts. No policy is activated automatically.
3. New parcel requests retain the current version and must satisfy its item, size and weight limits. Publication and creation serialize against the policy head. A valid replay keeps its original commitment even after policy changes.
4. Return transitions enforce the committed version's allowed reasons. A null policy preserves previous behavior. An empty reason list disallows returns. Other transitions and financial responsibilities retain their existing owners.
5. Customer and authorized parcel participants can read the applicable policy information. Unassigned Captain offers do not disclose committed parcel policy or private parcel details.

## Reference decision

The existing parcel workflow supplies identity, custody and replay ownership. The inspected [Fleet-Ops Payload](https://github.com/fleetbase/fleetops/blob/2a3f4214c397ed9978c8714888b3044866ced628/server/src/Models/Payload.php) at revision `2a3f4214c397ed9978c8714888b3044866ced628` relates entities and a return place to a payload. BTHWANI retains its own explicit versioned policy and uses existing parcel reason codes. No external code or operating limits are imported.

## Acceptance

- PostgreSQL verifies authorization, explicit publication, version history, bounded input, replay, policy snapshots, return enforcement and private offer readback.
- Go verifies HTTP validation, authorization delegation and error mapping.
- Operator verifies explicit policy review, durable identical retry and conflict recovery. Customer and Captain verify policy presentation and eligible actions through their own application journeys.
- Concurrent publication and parcel creation, migration recovery and the integrated synthetic journey require verification before acceptance.
