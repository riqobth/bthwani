# Order delivery destination pins

A Customer selecting a saved address at checkout carries its optional
coordinate pair into the order's immutable destination snapshot. An edited
street or a different service area must not inherit a saved pin. Orders without
pins remain valid. Only authorized order readers receive the snapshot, and
legacy HTTP clients retain their previous representation.

Acceptance includes invalid pairs, conflicting retries, authorized durable
readback after address deletion, and the Customer checkout journey.
