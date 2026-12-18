# Plan

Use Commerce order ownership and existing Store grants to authorize a single
message journal. Serialize writes with order closure and grant revocation.
Expose separate Customer and Merchant routes in OpenAPI and use the shared
Expo interaction for both applications. Keep money and fulfillment untouched.

Graphify's local Commerce extraction produced 203 nodes and 568 edges,
including order ownership and existing scoped commands. Fulfillment remains
separate. The existing order boards and Merchant lookup supply the interaction
reference. Reuse shared RTL controls and semantic tokens. Spec Kit's local
specification, plan and task templates informed these artifacts.
