# Merchant stock priorities

## Outcome

The Merchant can open current stock from a short list of popular discrete offers
that need attention. Each suggestion explains its current stock and the number
of completed orders containing the offer in the selected period.

## Scope

Use the existing Store performance window and its five most frequently ordered
historical offers. Match each to the same current Store offer, title and unit.
Include only enabled offers with the existing catalogue stock attention signal.
Exclude measured offers from this discrete-stock comparison. Show the scope and
observation time. A missing or changed offer is never treated as zero demand.
The suggestions are read-only and open the existing authorized stock editor.

## Acceptance

- Enforce the current Store grant and reject another Store or a revoked grant.
- Rank empty stock first, then completed-order count, then lower stock and ID.
- Use current available stock and the existing catalogue attention definition.
- Preserve the original performance endpoint and its historical definitions.
- Display loading, unavailable, empty and updated states in Arabic. Switching
  Store or period must discard late responses from the previous context.
- Verify the real Merchant journey, scoped data, stale titles and units, and
  the no-model path. No stock movement or purchase is created.
