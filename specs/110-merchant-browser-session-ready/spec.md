# Merchant browser session readiness

The account and Store chooser share one authenticated workspace header across initial restoration, automatic Store selection, and Store changes. Hydration may disable Store writes while busy, but must not unmount the account disclosure. An explicitly requested logout once enabled must invoke the identity authority and confirm revocation; the other tab must hide prior account data on focus. Preserve draft recovery and the independent embedded preview.
