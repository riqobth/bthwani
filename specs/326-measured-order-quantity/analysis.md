# Acceptance analysis

The bounded outcome covers one measured line, wallet payment and central or
branch pickup. It does not authorize delivery, mixed payment, coupons, partial
fulfillment, changed quantities or partial refunds.

## Design review

The fresh design and structure reviews identified three material risks.
Central pickup now captures and validates the reviewed address under lock.
Commercial terms have a separate revision from inventory movement, with
live stock rechecked under lock. Store performance aggregates measured
base quantities by offer and kind, separately from discrete counts.

The existing reservation, lot, payment and refund owners remain authoritative.
Fixed packs cannot represent arbitrary measurements, and a separate ledger
would duplicate obligations. The shared owner requires explicit guards for
legacy readers and unsupported writes.

## Verification

Spec Kit 1.5.1 was checked against the existing specification and plan.
Native source navigation was sufficient for this scope. The 100x property
check caught all 8 planted SQL defects. The test covers selected defects only.

- PostgreSQL migration and recovery qualification passed 614 checks in
  approximately 484 seconds, including concurrent stock and terms checks.
- The real Chrome qualification passed 52 checks, including lost responses,
  durable checkout recovery, physical receipt and full synthetic refund.
- Postman passed 23 requests and 92 assertions across 7 operations.
- Go tests and vet, affected Web builds and typechecks, and check:live passed.

Android and iOS physical-device acceptance remains open. Go race testing
requires a C compiler unavailable on this host. The hosted security scan
remains limited by its managed filesystem profile. No production payment
provider or commercial terms were enabled.


### Current-schema compatibility correction (migration 289)

The full integration exposed that migration 287's protected renaming of two
legacy inventory functions left three parameter qualifiers bound to their old
names. A forward migration corrects those qualifiers without changing prior
migration digests, function grants, scope or stock contracts. The existing
measured-sale fixture now executes the ordinary supplier-reviewed purchase and
shipment paths as `scope_runtime`, checking rejection, replay, and the denied
legacy entry points. The same current-schema fixture reproduces the failure on
288 and passes after upgrading to 289. No production data was touched.

### Measured offer pagination recovery

Store and marketplace browsing now stop after a short or empty response,
including when the final nonempty page contains exactly 24 offers. Marketplace
navigation retains the preceding cursors so customers can return from an empty
page. The client tests cover full, short and empty pages. The Chrome journey
passed with synthetic paginated responses over real offer data, including
return navigation, alongside its existing 52 qualification checks. Native
device acceptance remains open.
