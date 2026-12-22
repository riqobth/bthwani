# BTHWANI

[![Repowise](https://api.repowise.dev/badge/wiki/riqobth/bthwani.svg)](https://repowise.dev/repo/riqobth/bthwani)

New independent multi-service product for Yemen. This is the active product repository; it includes a synthetic local journey through Merchant, Customer and Captain. Customer, Merchant and Captain target Expo/React Native on Web, Android and iOS; Operator targets React/Vite on Web. Go and SQL are the primary backend direction, with qualified reuse of mature components. FieldMarketer is deferred. No reference project code, runtime, secrets or data are imported by bootstrap.

- [Agent instructions](AGENTS.md)
- [Product](docs/PRODUCT.md)
- [Architecture](docs/ARCHITECTURE.md)
- [Development](docs/DEVELOPMENT.md)
- [Security](SECURITY.md)

Current bootstrap verification (requires Python 3; no product dependencies):

~~~sh
python3 -B -m unittest discover -s tools -p 'test_*.py'
python3 -B tools/check-docs.py
~~~

For a prepared Linux workstation, see [Merchant development and qualification](tests/journeys/merchant-store-access/README.md). Run `./dev live up` for the persistent synthetic Customer preview, `./dev live up all` (or `./dev live up customer merchant ...`) for multiple interfaces at once, or `./dev` for isolated qualification. A single same-origin gateway on `127.0.0.1:60279` routes each interface by hostname (`http://customer.localhost:60279`, `http://merchant.localhost:60279`, `http://captain.localhost:60279`, `http://operator.localhost:60279`) so browser cookies stay isolated per role while the API, identity service and database are shared. Stop one interface with `./dev live stop <role>`, or inspect all active services and URLs with `./dev live status`. See the [Customer and Captain delivery preview](tests/journeys/merchant-store-access/README.md#local-delivery-preview) for a funded sample order and handover.

Public visibility is not an outbound software license. Licensing and third-party asset admission require owner decisions before code adoption. The existing BTHWANI portfolio remains preserved outside this repository.
