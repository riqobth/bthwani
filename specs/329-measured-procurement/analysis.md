# Consistency analysis

The existing measured offer uses integer base units and an immutable root
stock kind. Purchase quantities must refer to that identity, never to the
legacy display label. The existing purchase owner locks the order before the
receipt namespace and location stock. Preserve that order for typed commands.
The legacy guards currently reject measured writes; leave them in place.

Receipt and cancellation replay have different evidence tables. Compare the
full command input before returning an existing receipt. A rejection has no
stock effect. A cancellation consumes only the unreceived remainder.
No approved commercial price or payment rule is needed for this inventory
increment. Verify all affected consumers and preserve existing data.

## Qualification

- The design review identified shared receipt identities and lot expiry as
  cross-path risks. Both are checked at the Inventory owner under the existing
  locks. Independent implementation review found a central receipt replay gap;
  the guard and a regression for that path are present in the final candidate.
- The isolated PostgreSQL migration suite passed 648 checks. The focused
  runtime-role procurement suite passed after adding the central receipt case.
  Concurrent receipt/cancellation, replay, grant revocation and legacy
  compatibility are covered.
- The Merchant browser and Postman journey passed through the runtime
  dispatcher: 43 checks in 32.43 seconds; 11 saved requests and 44 assertions.
  Browser coverage includes a lost response, reload, partial branch receipt,
  rejection, cancellation and supplier access. The Web export, `check:live`
  and `check:fast` passed.
- The bounded `100x` readback check holds; removing the stock identity check
  from an isolated compiled copy caused the expected failure. This does not
  establish exhaustive correctness or throughput.
- Spec Kit was initialized outside the product. The source relationships were
  clear from the owning SQL and its callers, so Graphify extraction was not
  needed. CodeRabbit was not given unpublished source. Native device acceptance
  remains open: no device was connected.
