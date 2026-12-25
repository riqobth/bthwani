# Analysis

## Root cause

`fulfillment.captain_vehicles` has one mutable row per Captain. Person-bound
holds and mutable vehicle details cannot prove which physical vehicle was
used historically. A plate may be reused or collide. The existing document
review invalidation in 00125 and person-bound hold enforcement in 00176 and
00177 remain in force. Store, ride and parcel have separate task transitions.
The existing Store delivery fence in 00251 does not reserve a physical
vehicle across task owners.

## Source and reference decision

BTHWANI source owners include migrations 00110, 00120, 00125, 00127, 00157,
00161, 00176, 00177, 00178, 00182, 00183, 00198, 00203 and 00251. The
registry follows their existing ownership and protects their live paths.

The read-only Fleetbase-derived platform at
`e67d253d2bb9fdf81c69d75800c54e8c1049168d` contains
`packages/fleetops/server/src/Models/FleetVehicle.php`,
`InspectionSubmission.php`, `MaintenanceSchedule.php`, and
`packages/fleetops/server/src/Orchestration/Engines/DriverAssignmentEngine.php`.
Fleet-Ops upstream at `a672cd15f38199ae8f32e392a54e08c24999613f` was
inspected at `server/src/Models/Vehicle.php`,
`server/src/Models/InspectionSubmission.php` and
`server/src/Orchestration/Engines/DriverAssignmentEngine.php`. These separate
vehicle and inspection identity from driver assignment. Adapt independent
records and scoped review. Their matching rules do not establish BTHWANI's
safety or custody requirements. No code was imported.

## Boundaries and risks

A provisioned authority defines the canonical reference within its namespace.
A reviewer must establish physical identity from authorized evidence and
reject ambiguity across namespaces. The permanent key is retained across
edits and rejection. An identity collision requires a duplicate decision,
never an automatic merge or transfer. Identity authorities and reviewers
require separately authorized provisioning.

The registry preference is provisional. Registry identity review and legacy
vehicle review are independent decisions. A change to either review does not
approve the other. Legacy holds, assignments, document review and finance
retain their existing authority. Slice 313 must reconcile
unprovable legacy history, integrate a common reservation and recheck the
captured identity in each owning task transition. It must preserve existing
overlaps, task custody, financial effects and recovery. No service document
matrix, permitted vehicle classes, legal expiry interpretation or production
grant is assumed.

## Independent review authorities

Registry identity review, legacy vehicle review and document review are separate
decisions. Migration 00277 synchronizes changes to legacy vehicle fields, but
does not propagate legacy review state to the registry or registry review to
legacy verification or document reviews. Neither review automatically grants
the other. A legacy rejection can coexist with a verified registry entry.
The registry remains provisional and cannot authorize assignment. Slice 313
must reconcile applicable legacy decisions and vehicle-scoped safety evidence
before cutover. Registry selection alone cannot release a hold or establish
service-specific eligibility.

## Verification evidence

The isolated locked-migration run passed 580 checks in 381 seconds, including
the registry upgrade and PostgreSQL fixture. Separate PostgreSQL sessions
exercised concurrent review, selection and legacy writes. The integrated
Captain and Operator Chrome journey passed 30 runtime checks in 35.36 seconds.
It covered lost responses, exact replay, preference, denied access and recovery.
The local Postman collection passed 12 cases and 48 assertions. Focused Go and
client tests, both web exports and type checks, `check:live` and `check:fast`
passed. A disposable 100x client boundary exercise killed 15 of 15 seeded
mutations. This sample does not establish exhaustive coverage.

Native interaction was not verified on a simulator or device. Shared web
evidence supports this development checkpoint, with native acceptance retained
for a qualified native run. Cross-service assignment and safety acceptance
remain in slice 313.
