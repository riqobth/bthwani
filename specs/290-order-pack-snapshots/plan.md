# Plan

Capture the typed stock measurement when inserting an order item. Keep the snapshot private and expose it through the existing authorized order views. Do not infer historical measurements from labels. Opt in to the expanded HTTP representation and vary responses by the request header. Validate the client response and render the total using integer arithmetic.

Reuse the fixed-pack reference comparison in specs/289-exact-measured-pricing/plan.md. Fleetbase's variant weight does not define an order measurement snapshot. No external code was imported.
