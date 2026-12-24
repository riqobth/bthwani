# Plan

Reuse the existing BTHWANI sqlc compatibility helper for migration 224.
Stage migrations, configuration and every domain query in one shared owner.
Run the qualified generator on that stage and publish only verified outputs.
Use the same owner in live pre-build and clean qualification. Preserve the
original migrations for the locked PostgreSQL verification.

The pinned sqlc parser retains a renamed function in its schema view. Fleetbase
has no relevant dependency on BTHWANI's development toolchain. The compatibility
view stays local to sqlc and does not alter database behavior.
