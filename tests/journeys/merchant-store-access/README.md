# Merchant scoped Store access — product source candidate

Issue [#2](https://github.com/riqobth/bthwani/issues/2) owns acceptance.
The candidate implements scoped Store reads and draft creation, real synthetic
Kratos sessions and PostgreSQL data, a Merchant UI, authoritative OpenAPI,
typed SQL, ordered migrations and an independent native Goose lock executor.
A linked person needs active Merchant admission to create a draft. Ownership
and explicit read grants are separate. A suspended owner disables access.
POST /stores accepts a name and requestId. Repeating the same UUID and name
returns the original Store while access remains valid. A conflicting intent
returns 409. Creation confers no publication or ordering eligibility.
The app keeps an unresolved creation in memory across focus changes, scoped
to the verified identity. Resume requires a successful Store refresh before
retrying with the same request ID. Reloading the page or restarting the app
loses the in-memory ID. A list read can miss an in-flight creation. Do not
start a replacement request until the original outcome has been confirmed.
Unsaved profile edits survive focus changes only while the same identity,
Store access and draft revision remain valid.

Only the admitted owner with a current grant can read and update a private
draft via /stores/{id}/draft. PUT requires the last observed revision.
A complete profile can be submitted for review. Withdraw it before editing.
Submission records a pending state only. No approval or publication occurs.

The Store models at samriqobth/storefront@574e06c and fleetbase/storefront@1b6c0b0
(server/src/Models/Store.php) distinguish creation, company and network
membership. Those PHP models do not establish the admission and grant rules
required here. This slice implements those rules independently in Go and SQL.
Enrollment, delegation management, Operator review and publication remain separate.

## Persistent development

Use a Linux user systemd session, Docker Compose, locally available images
pinned in infra/dev/compose.yaml and the prepared tools below. The launcher
defaults to ~/.local/share/bthwani/toolchain, node on PATH and ~/.cache/bthwani.
Override paths with the listed environment variables. No lab path is required.

- `./dev live up` starts or reuses the shared stack and Customer preview at
  http://customer.localhost:60279 (with `http://127.0.0.1:60279` as an alias).
  Start multiple interfaces in one command with `./dev live up all` or
  `./dev live up customer merchant captain operator`. Each role uses its own
  `.localhost` hostname on port `60279` (`customer.localhost:60279`,
  `merchant.localhost:60279`, `captain.localhost:60279`,
  `operator.localhost:60279`) so browser cookies remain isolated per role in
  the same browser, with synthetic logins stored under `~/.local/state/bthwani`.
- `./dev live status` lists service health, URLs, and Compose state. Inspect
  host logs with `./dev live logs api`, `./dev live logs merchant` or
  `./dev live logs gateway`.
- `./dev live stop api` stops Air and the API only; `./dev live stop <role>`
  stops that role's UI server while keeping the shared gateway and other roles
  running. Run `up` to restore missing units.
- `./dev live stop` stops the stack while preserving the named database
  volume and private credentials under ~/.local/state/bthwani.

Metro watches the actual app (serving both Web and `--dev-client` on one server
per Expo app). Air checks schema fingerprints, caches unchanged sqlc and OpenAPI
outputs, and rebuilds Go. After a qualified forward migration, append its digest
to infra/dev/migrations.sha256 and run up. Changed history is rejected. Run up
after lock or manifest changes. Stop and restart after changing gateway,
identity or launcher configuration. The preview reserves loopback ports 60279
through 60282 (shared gateway, PostgreSQL, Kratos, Go API) and 61100 through
61103 (Customer, Merchant, Captain, Operator UI servers) and uses synthetic data
exclusively.

Set `BTHWANI_BROWSER=1` for `./dev` with the root lockfile-pinned
Playwright development dependency and a qualified sandboxed browser available. The default
uses the matching Chromium headless shell; on a host with a qualified official
Google Chrome installation, set `BTHWANI_BROWSER_CHANNEL=chrome`. Every Web
journey requires the Chromium sandbox and must fail rather than use an unsafe
fallback. Product CI enables the Merchant, delivery and onboarding browser flags
with the runner-provided Chrome and fails if the browser is unavailable. Browser
journeys live under their owning directories in `tests/journeys`; the shared
launcher is in `_shared`. The integrated fixture still coordinates cross-domain
state and cleanup. Local opt-in checks use separate synthetic accounts in the disposable database. The Store access journey
verifies readback before simulating response loss, retry across focus changes,
profile editing, submission, withdrawal and cross-tab logout.

## Isolated qualification

Run from the repository root with explicit qualified inputs:
- BTHWANI_GO: Go 1.27.5 executable
- BTHWANI_NODE: Node 24.24.0 executable
- BTHWANI_PNPM: pnpm 12.27.0 native executable
- BTHWANI_SQLC: sqlc 1.31.1 executable
- BTHWANI_OAPI: qualified oapi-codegen 2.9.0 executable (digest checked)
- BTHWANI_TS_OPENAPI: openapi-typescript 7.13.0 executable
- BTHWANI_AIR: qualified Air executable (digest checked)
- BTHWANI_CACHE: prepared gomod, gobuild, pnpm-store, npm-cache, npm-data
- BTHWANI_POSTMAN: optional qualified CLI 1.83.0 executable (otherwise explicitly NOT RUN) locally; Product CI requires it.
  Saved collections live in root postman/collections; the original OpenAPI is backend/contracts/http/openapi.json.
  The runner reconciles each saved method/path/status with OpenAPI and verifies all named assertions.
  Set BTHWANI_POSTMAN_EVIDENCE_DIR to save redacted assertion evidence outside the working tree.
  CI attaches this evidence to the exact tested revision; no Postman cloud reporting or fixture credentials.
  The local collection owns the expected request names and named assertions.
  A successful run must include every saved case and assertion exactly once,
  with matching execution totals and no failures. The verifier checks the
  pinned CLI output; equal aggregate counts alone cannot establish acceptance.
  Run without account credentials, cloud reporting or persistent fixture reports.
  The CLI's authenticated report-export mode is not required.

Execute ./dev. The runner uses an isolated source snapshot, readonly
offline builds, synthetic data, loopback addresses and pinned local
PostgreSQL and Kratos images. It checks regeneration, actual runtime,
session and Store boundaries, Web export, Metro and Go changes, and cleans
owned resources. It never deploys. Tool acquisition and a cold independent
bootstrap are not yet qualified.
Set `BTHWANI_NATIVE_BUNDLES=1 ./dev` when native target compatibility is
affected. This uses the same clean source snapshot and installed Expo/Metro
to export Android and iOS for Customer, Merchant and Captain offline, with
synthetic loopback endpoints, no dotenv loading, and temporary artifacts.
It validates each target's metadata and native Hermes bundle, reporting size
and SHA256. This is not a signed APK/IPA build, device journey, signing or
distribution acceptance. Without the flag the exports are explicitly NOT RUN.

The existing lab is not an authoritative source or a required code input.

First relocated product candidate: 110 runtime checks, 40 Postman assertions,
exit 0, 87.69s. The root workspace relocation retained the external resolved
lock section byte-for-byte. Go build, vet, SQL generation and strict TS passed.
See issue #2 for exact prior and current evidence.

## Acceptance scope

Verify this development increment against the current governance, including
the isolated runtime, migration lock and recovery, generated contract parity,
Merchant Web behavior and the affected native client logic. Track physical
device and simulator journeys, distribution rights, cold bootstrap and
production activation separately. Synthetic fixtures grant no production
authority. Keep issue #2 open until its integrated criteria are verified.

## Store Captain delivery

The synthetic journey exercises the Store-affiliated Captain method in
[Product](../../../docs/PRODUCT.md). It uses the current order revision for
every step. Refresh the order or task list after an uncertain response.
An immediate retry by the same actor returns the recorded revision.

1. The ordering Customer requests delivery of a ready order with a wallet
   hold and an immutable delivery destination reviewed at checkout via POST `/orders/{id}/delivery` with `action=request`. An unclaimed
   offer can be withdrawn with `withdraw` for Store pickup. In this synthetic
   preview each new offer lasts five minutes. Once expired it disappears
   from the Captain board. Both order views show `expired` until the Customer
   withdraws or sends `request` with the current revision. Neither expiry
   nor a fresh request changes the existing hold. Retrying the original
   command never extends the deadline.
2. An active affiliated Captain with current availability finds the offer
   via GET `/orders/deliveries` and sends `claim` to the delivery endpoint.
3. The Merchant refreshes Store orders and chooses `authorize` or
   `reoffer` on the Store transition endpoint. Before recorded pickup, the
   Merchant may explicitly confirm the package is still in the Store and
   revoke authorization. The exact order revision serializes this with
   pickup. The Store can reoffer an addressed order; an unaddressed historic
   assignment is withdrawn instead so the Customer can cancel. Recorded
   custody never permits reassignment.
4. The assigned Captain confirms `pickup`. At handover the Captain shows the
   eight-character code from their task. The ordering Customer enters it in
   `handoffCode` with `receive`. A mismatch delays another attempt by three
   seconds. Confirmation clears the code and retains the actor and event time. Only then can the existing
   Store settlement run. No Captain fee or earnings policy is implied.

The fixture supplies admission and affiliation. Captains opt in to offers. The code records
exchange between authenticated roles. Physical identity verification,
destination handling, independent recipients, exceptional
custody recovery and tracking remain outside this synthetic journey.


### Local delivery preview

`./dev live up all` creates and prints private synthetic login file paths for
Customer, Merchant, Captain and Operator. Starting an individual role prepares
its login as well. Android opens one installed development client in the
foreground, with Customer preferred for `all`.

Use `./dev live up all --delivery-demo` (or `./dev live up captain --delivery-demo`)
on the prepared synthetic workstation. This opt-in fixture creates separate
synthetic logins, a published bakery, and one wallet-funded ready order.
Repeating the flag preserves the current order. Credentials stay in the private
state directory printed by the launcher. Open each role's isolated hostname
(`http://captain.localhost:60279`, `http://customer.localhost:60279`,
`http://merchant.localhost:60279`) in parallel browser tabs—each hostname has its
own cookie jar, and all roles can run simultaneously.

1. In Captain (`http://captain.localhost:60279`), start receiving offers for 15
   minutes or one hour.
2. In Customer (`http://customer.localhost:60279`), request delivery, then accept
   the offer in Captain.
3. In Merchant (`http://merchant.localhost:60279`), select مخبز التجربة and
   authorize pickup.
4. In Captain, confirm pickup and show the code, then confirm receipt in
   Customer. Stop the preview with `./dev live stop`.

Captain availability uses a server deadline. A stop or expiry prevents new
claims and preserves accepted missions. Refreshing the app or retrying a
command does not extend availability. The duration choices are local preview
controls. Store membership and Captain admission are still separately managed.
The apps refresh status every 12 seconds while active. There is no GPS capture.
Customer also supports guest discovery and a single-Store cart. Open a Store
from the marketplace or use the same URL with `?shop=<published Store id>`.
Sign in to reserve stock. The app submits the reviewed title, unit, currency
and unit price on each line. Any mismatch rolls back the reservation. Legacy
requests without any expected offers retain server pricing. Confirm wallet
payment separately. The delivery demo funds only the original order.
A zero-total order requires pickup at checkout and retains that pickup if the
Store changes methods later. For positive totals, including mixed carts, the
Store must allow pickup at walk-in completion or delivery at dispatch request.
A method change does not revoke an active dispatch or invalidate a retry of
a committed command. Refresh Merchant orders to reload service methods.
Cancellation while pending releases an existing hold and restores stock.
A lost checkout reply can be retried with the same request ID in memory.
After restarting the app, check order history before creating another order.
Captain enrollment and payout are outside this preview.

For the optional two-browser test, provide
the Playwright environment described above and set `BTHWANI_DELIVERY_BROWSER=1`
when running `./dev`. It uses separate browser contexts for the two real Web
exports against disposable Kratos and PostgreSQL services. It drops a committed
checkout reply, retries, pays, cancels and verifies stock and wallet recovery.


### Isolated local preview data

Keep editing the primary checkout. When pending schema changes cannot be applied to saved local data, stop its owned preview and use `./dev live up all --profile preview --delivery-demo` (or the desired roles). Profiles share the same loopback ports and source tree, so only one data profile may run at once (while all four app roles within a profile run in parallel). Each profile has its own synthetic database, identity configuration and state. The optional private `active-profile` file inside the checkout's original local state directory selects the default for ordinary `./dev live` commands; `--profile default` explicitly selects the original data. Mark a retained, inactive data profile with a private `preserved` file inside its state directory to prevent `live up` from starting or migrating it, even when its ports are free. Keep the marker until an explicitly authorized and qualified recovery or upgrade; status and stop remain available. Do not start the original data with an incompatible or unaccepted schema. Stop a profile without removing its volumes, and preserve backup/recovery material before switching. No additional Git checkout is required.

### Recovery when the checkout backend is rolled back

Keep the checkout UI that supports explicit recovery available when rolling
back the API. Do not serve the pre-handover UI as the recovery surface for
customers with saved delivery reviews: that shipped client cannot explain
an incomplete legacy projection. The maintained client checks for a
committed receipt first. On a definitive conflict it retains the saved
attempt and offers explicit closure and a new review; it does not silently
drop the destination, reserve different terms, close, cancel, or release
an existing order. Verify the old-binary read/close path and the maintained
browser recovery flow before choosing a rollback pairing. This is not
approval to activate a deployment.

## Local synthetic wallet confirmation

Run `./dev live up all --wallet-demo` to seed a separate Customer account
and two synthetic transfers. The command prints the private local login file
location and the two transfer references. Use the Operator preview to
reconcile a reference, then open the Customer account to read its receipt.
The second provider begins in the pending state.

The synthetic payment service listens on loopback. Its transfer fixtures are
in memory and are reseeded when `--wallet-demo` is used again after a restart.
Confirmed and failed receipts remain in Finance and can be recovered by the
original reference. The demo does not activate a real payment provider.

The demo also provisions a synthetic Finance reviewer. To exercise a wallet
change, request one of the printed candidate wallet references in the Customer
account, then run `./dev live up all --wallet-demo` again to seed the provider's
ownership proof for that request. The Operator can then record the verification
and approve or reject it. Proof expires ten minutes after the request.
