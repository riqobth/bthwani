# BTHWANI local synthetic data

## Scope

This policy owns the lifecycle of synthetic data in the local development market. Product requirements remain in [PRODUCT](PRODUCT.md), domain ownership in [ARCHITECTURE](ARCHITECTURE.md), engineering acceptance and migration procedures in [DEVELOPMENT](DEVELOPMENT.md), and security obligations in [SECURITY](../SECURITY.md).

## Daily market

Initialize a small, useful market in the daily local profile. Include published stores, offers, stock and authorized accounts sufficient to exercise the available Customer, Merchant, Captain and Operator journeys. Use configurable synthetic examples and add scenarios as needed. Exact names, prices and counts are development inputs.

Use the owning domain operations for business changes, including publication, consent, inventory, orders and financial records. Use the local identity and payment providers. Keep orchestration in local development tooling. Applications read persisted data through their authorized contracts and allow normal authorized edits.

Ordinary restarts preserve data, user edits, revoked consent and completed operations. Repeated initialization must not duplicate records or overwrite edits. Detect conflicts and expose partial failures with a safe retry path. The local profile records successful initialization. Later starts leave the market alone, even when the seed source changes. A scoped reset recreates it from the current source. Additional scenarios are explicit and bounded. Automated market activity is optional and must not alter the daily market unexpectedly.

## Schema changes and reset

Synthetic data may be deleted and recreated without owner approval in the confirmed disposable local profile. Update affected scenarios alongside domain or schema changes. A compatible migration may retain local data. An incompatible applied history requires a scoped reset and recreation under the [migration policy](DEVELOPMENT.md#development-and-test-data). Do not retain obsolete schemas or compatibility paths solely for synthetic records.

Reset is explicit and scoped to the selected owned profile. A failed seed must not silently erase the database. Persistent environments with real data or consumers require their authorized migration and recovery procedures.

## Isolation and verification

Keep credentials and generated state outside public source control. Provision only the owned local target. Use local simulated payment, mail and notification behavior. No production credentials, real transfers or external delivery are permitted. Synthetic actors retain normal authorization and financial constraints.

Verify a fresh market, repeated startup, preserved edits and consent, safe retry, scoped reset and reconstruction after schema changes. Check visible data and affected journeys in the applications, including durable results and applicable failure cases. Health checks alone do not establish journey acceptance. Isolated tests may start without the daily market.

## Local commands

Run `./dev live up all` to initialize the daily development market and start the four applications. Role-specific starts share the same market. Login files are printed by the command and remain outside Git.

Use `./dev live up all --no-market` to skip initialization without deleting existing data. Explicit test profiles omit the daily market by default. Use `./dev live up all --profile market-test --market` to initialize one in an isolated profile. Profiles share ports, so stop the active profile first.

Use `./dev live reset` to delete the owned daily profile. Start it again to rebuild the market. For a named profile, pass the same `--profile NAME` to reset and start. The optional `--delivery-demo` and `--wallet-demo` scenarios remain available.

Run `python3 -B infra/dev/verify-market.py` to verify initialization and replay in a disposable PostgreSQL container. This check uses synthetic identities without starting the application or identity provider. Verify affected browser journeys separately.
