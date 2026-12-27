# 206 — Merchant Selection of a Specific Eligible BTHWANI Captain

**Issue:** #55 (`Complete Store fulfilment, dispatch and fleet operations`)
**Authority:** [PRODUCT](../../docs/PRODUCT.md) (line 81), [BTHWANI-PRODUCT-AUDIT.ar.md](../../docs/BTHWANI-PRODUCT-AUDIT.ar.md) (line 106)

## Requirements

1. **Default behavior preserved**: automatic distribution (`target_captain_id IS NULL`) remains the default for BTHWANI delivery.
2. **Scoped candidate discovery** (`fulfillment.list_store_bthwani_candidates`):
   - Authorized Store owner with active `identity.store_access_grants` only.
   - Returns only active, currently available BTHWANI Captains with no active vehicle safety hold (excluding the Store owner).
   - Exposes only permitted professional fields (`captainPersonId`, `vehicleType`, `availableUntil`). Never exposes personal phone, email, plate number, or precise location.
3. **Time-limited targeted offer** (`fulfillment.offer_to_bthwani_captain`):
   - Only for `status = 'ready'`, `handover_method = 'delivery'`, `delivery_source = 'bthwani'` orders with valid payment hold or selected platform cash.
   - Only when no active assignment/unexpired offer exists (`task` NULL, `withdrawn`, or expired `offered`).
   - Rechecks captain eligibility, availability, and absence of active safety hold under `FOR SHARE` locks.
   - Does not create `fulfillment.memberships` (no Store affiliation) and does not alter financial responsibilities.
   - Idempotent replay on matching `(target_order, revision - 1, actor, 'target_offer', selected_captain)`. A changed selection conflicts.
4. **Consent, conflict prevention, and recovery**:
   - In `fulfillment.transition`, only `target_captain_id` may `claim` or `decline` a targeted `offered` delivery.
   - On `claim`, clears `target_captain_id`, sets `captain_id`, and rechecks eligibility/availability/safety hold.
   - On `decline` (targeted `offered` -> `withdrawn`) or expiry, the Merchant may select another eligible Captain (`offer_to_bthwani_captain`) or return to automatic distribution (`reoffer_automatic`).

## Recovery readback

The Store order projection exposes a withdrawn delivery after a Captain declines.
Automatic reoffer requires an existing withdrawn or expired delivery.
The Merchant can select another eligible Captain or return the order to automatic
distribution. Other audience projections retain their existing visibility.
Verify the Store readback and both recovery controls against the owning functions.

### Lost dispatch response

After a targeted offer or automatic reoffer loses its response, the Merchant
reads the owned order again. An immediately succeeding offered revision may be
confirmed by replaying the identical command against the owning function.
Conflicting commands must fail. If the order cannot be read or has moved on,
the Merchant reviews its current state before another dispatch.
