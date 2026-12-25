# Analysis

## Root cause

- The current Customer form treats both pins as optional, matching the OpenAPI schema and the TypeScript request validator.
- OpenAPI permits absent or nullable coordinates. A generated Go numeric field alone would not detect an omitted field because it decodes as zero, so HTTP must check raw field presence and null explicitly.
- PostgreSQL accepts both pairs as null in the current 18-argument writer. Earlier 7-, 8- and 12-argument `SECURITY DEFINER` overloads remain executable by `scope_runtime` and pass nulls to that writer.
- Existing SQL fixtures still call these overloads, which masks whether every current caller can satisfy the product contract.

## Decision

Correct the single current parcel creation path at every boundary. Require both pins in the HTTP schema, actual request parsing, API client and UI. Require both pairs in the 18-argument database function and drop the old callable write overloads after migrating current consumers and fixtures. Keep table columns nullable so historical rows and their readback remain truthful. Do not fabricate coordinates or add automatic geocoding or device permission.

Read validation remains different from creation validation: Customer, assigned Captain and Operator may read historical rows with null pins; a new request may not omit either pair. Unassigned Captain offer privacy is unchanged.

## Reference-to-product decision

Fleet-Ops at `2a3f4214c397ed9978c8714888b3044866ced628` stores a Place with address and location details; its create request accepts coordinates or an address suitable for geocoding. This confirms the useful address/access/pin shape. BTHWANI adapts that shape to its own PostgreSQL-owned parcel request and rejects missing map pins because its approved Product and audit decision 67 require both selected points before confirmation. Rights/integration: reference source inspection only; no code copied.

## Risk and recovery

- Removing old SQL signatures is safe only after current callers are migrated. Verify current callers, runtime grants and `to_regprocedure` for each removed overload. Historical fixtures run against their original migration versions.
- The migration must not rewrite existing parcel rows or change nullable readback behavior.
- Pin changes are part of request identity. Existing idempotency conflict and original-request recovery remain authoritative.
- Native map controls are shared with existing location selection. Keep manual entry and no-location-permission behavior; native touch interaction remains a distinct acceptance item if no compatible device is available.
- Web currently supports manual entry. An interactive Web map needs the owner's provider decision and qualification of rights, data and operating terms under section 14 of the product audit. Parcel map selection is required by decision 67.

## Toolchain notes

Spec Kit 1.5.1 was initialized in a disposable `/tmp` project because the product repository intentionally has no `.specify/` directory. Its bundled plan/tasks templates were reconciled into this existing Spec 224; no Spec Kit infrastructure or competing constitution was added to the product.

The workspace SQLC 1.31.1 generation stops at the existing `00224` function rename because SQLC reports `valid_offer_import_commands` already exists. The Logistics query was generated with the same pinned SQLC and package configuration on a disposable schema copy excluding that unrelated Catalogue migration. PostgreSQL migration verification remains required for the actual complete schema.

## Verification and review

- The complete migration qualification passed 574 checks in 375.98 seconds. The new parcel fixture was also run against the complete schema through v272 in a disposable PostgreSQL container and passed in 30.47 seconds, including cleanup. The fixture is wired into the current migration runner.
- The focused Go Logistics and HTTP tests passed. The client suite passed 422 tests in 4.52 seconds. The three Web builds and native configuration checks passed.
- The isolated mobility journey passed 88 API checks and authenticated Customer, Captain and Operator Chrome interactions in 159.99 seconds. Its containers and anonymous volumes were removed.
- A sampled 100x invariant check caught 2/2 planted defects in a disposable copy, covering missing/null fields and latitude bounds. No product verification ledger was added.
- Fresh-context review found the replay-validation wording and an incorrect audit citation. Both were corrected. The review found no further structural or privacy defect in the inspected scope.
- PostgreSQL owns the write and replay invariant. The migration does not backfill or rewrite historical rows. Older binaries can still create valid pinned requests through the 18-argument writer. Requests without pins fail closed, and removed legacy SQL overloads are not restored by a down migration.
- CodeRabbit's CLI uses a hosted review service. No authorization to transfer private source to that service was established, so no hosted review was started. The local review, Go/SQL checks and real browser journey provide the available evidence. Postman would duplicate the actual HTTP failure and recovery checks in this slice.
- Interactive Web map selection and physical Android/iOS map interaction remain unaccepted. Provider selection and activation require the owner's separate decision.
