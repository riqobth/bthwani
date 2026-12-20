# Analysis

The previous Operator update function accepted every custody state and could overwrite a quote after assignment. The existing Captain transition function owns acceptance, pickup and delivery. Serialize Operator updates against the same parcel row and limit them to unassigned requests. Cancellation preserves any existing quote.

Require a quote before assignment so an accepted parcel cannot become permanently unpriced. Legacy records remain intact. Unassigned historical records in custody states require an explicit recovery decision.

## Verification

- PostgreSQL locked migration verification passed 274 checks, including v134, unquoted assignment denial, immutable assigned quotes and authorized custody transitions.
- Focused mobility/logistics HTTP and Chrome qualification passed 43 checks. Concurrent acceptance assigns once. The Operator sees assigned parcels read-only, and the Captain completes pickup and delivery.
- `check:live`, `check:fast` and canonical OpenAPI validation passed.
- Browser evidence uses synthetic accounts. Native device qualification and broader proof, documents and invoicing remain open. Historical unassigned custody records were not changed.
