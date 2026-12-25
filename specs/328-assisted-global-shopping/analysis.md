# Reference and consistency analysis

Owner: [#91](https://github.com/riqobth/bthwani/issues/91).

## Boundaries

Per [#91](https://github.com/riqobth/bthwani/issues/91), assisted global shopping
is kept independently governed from parcel transport (`logistics/parcels`) and
normal Store checkout (`commerce`). Existing Finance custody/settlement and
Fulfillment local assignment owners are reused at their proper lifecycle
boundaries rather than duplicated.

## Current status

Specification, plan and task decomposition created. Implementation tasks T002–T007
remain pending. No real external purchases, FX providers or commercial terms are
authorized in this scope.
