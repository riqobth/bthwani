# BTHWANI

New independent multi-service product for Yemen. This is the active product repository; it includes a synthetic local journey through Merchant, Customer and Captain. Customer, Merchant and Captain target Expo/React Native on Web, Android and iOS; Operator targets React/Vite on Web. Go and SQL are the primary backend direction, with qualified reuse of mature components. No reference project code, runtime, secrets or data are imported by bootstrap.

- [Agent instructions](AGENTS.md)
- [Product](docs/PRODUCT.md)
- [Architecture](docs/ARCHITECTURE.md)
- [Development](docs/DEVELOPMENT.md)
- [Security](SECURITY.md)

Check governance documents with `python3 -B tools/check-docs.py`.

On a prepared Linux workstation, run `./dev live up` for the persistent synthetic Customer preview or `./dev live up all` for all interfaces. The same-origin gateway on `127.0.0.1:60279` routes Customer, Merchant, Captain and Operator by hostname. Stop an interface with `./dev live stop <role>` and inspect services with `./dev live status`. The daily profile initializes a synthetic market on first use. See [local synthetic data](docs/LOCAL-DEVELOPMENT-demo-DATA.md) for reset and isolated profiles. Run `./dev` for an isolated source build.

Public visibility is not an outbound software license. Licensing and third-party asset admission require owner decisions before code adoption. The existing BTHWANI portfolio remains preserved outside this repository.
