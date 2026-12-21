# Analysis

The same physical stock may back multiple offers. Summing independently calculated offer availability would overstate bundle capacity. Group by stock ID and divide saleable central quantity by total units required per bundle. The preview is a point-in-time estimate; checkout must revalidate and reserve actual components when bundle sales are implemented.

## Verification

The isolated PostgreSQL fixture verifies shared stock aggregation, separate stock constraints, expired lots, unauthorized access, invalid selections and unchanged balances. The Merchant Chrome journey verifies failure, retry, Arabic quantity input and result invalidation. Go decoding and client contract tests cover malformed requests and responses. Merchant Web export and check:live and check:fast passed.

The preview uses central stock only and does not create or sell bundles. Assembly, component reservation and order settlement remain open under issue 24. Fresh-context design review was unavailable because additional agents were not authorized. The local review covered stock identity, permissions, expiry and the absence of inventory writes.
