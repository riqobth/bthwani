# Fixed packs in catalogue imports

Owner [#24](https://github.com/riqobth/bthwani/issues/24).

A Store owner can explicitly create fixed-measure shared catalogue offers
from the existing CSV or workbook review and resume the approved job after
interruption. A row may supply a measurement kind, base amount and reference
rate. The existing unit, pack count and pack price must agree exactly with
those values. Units without explicit measurement remain opaque.

Only new offers may carry measurement. Existing offers must be edited through
their existing revision-aware workflow. Import never converts stock or changes
pack size. Counted stock and custody restrictions remain with Inventory.
Variable fulfillment, rounding and changing historical stock are outside scope.

The Catalogue job validates and stores the complete reviewed command and uses
the existing measured creator for each new pack. Retries retain the original
request identity, and successful rows remain confirmed. Old commands remain
readable and executable. The Merchant sees the exact quantity and price before
approval, and can recover a job with its original commands.

## Acceptance

- Validate complete measurement, exact price and whole-pack quantities at
  the server, including malformed, overflow and conflicting inputs.
- Verify authorization, duplicate variants, request replay and durable
  progress across interruption. Reject measured updates to existing offers.
- Verify new stock retains its typed measurement through public comparison
  and order snapshots. Preserve legacy imports and tracked-stock safeguards.
- Exercise CSV and workbook mapping, review, confirmation and recovery in
  the Merchant journey.
