#!/bin/sh
# Bounded development qualification; not a production launcher.
set -eu
cd "$BTHWANI_WORKTREE"
for tool in "$BTHWANI_GO" "$BTHWANI_PNPM" "$BTHWANI_NODE" "$BTHWANI_SQLC" "$BTHWANI_OAPI" "$BTHWANI_TS_OPENAPI" "$BTHWANI_AIR"; do
 test -x "$tool"
done
export PATH="$(dirname "$BTHWANI_NODE"):$(dirname "$BTHWANI_GO"):$PATH"
export GOTOOLCHAIN=local GOPROXY=off
export GOMODCACHE="$BTHWANI_CACHE/gomod" GOCACHE="$BTHWANI_CACHE/gobuild"
export XDG_CACHE_HOME="$BTHWANI_CACHE/npm-cache" XDG_DATA_HOME="$BTHWANI_CACHE/npm-data"
export EXPO_NO_TELEMETRY=1 EXPO_OFFLINE=1
export EXPO_PUBLIC_CUSTOMER_ORIGIN="${EXPO_PUBLIC_CUSTOMER_ORIGIN:-http://customer.localhost:13000}"
if [ -n "${BTHWANI_BROWSER_COVERAGE_DIR:-}" ]; then
 export BTHWANI_BROWSER=1 BTHWANI_DELIVERY_BROWSER=1 BTHWANI_ONBOARDING_BROWSER=1
fi
case "$("$BTHWANI_GO" version)" in "go version go1.27.5 "*) ;; *) exit 2;; esac
test "$("$BTHWANI_NODE" --version)" = v24.24.0
test "$("$BTHWANI_PNPM" --version)" = 12.27.0
test "$("$BTHWANI_SQLC" version)" = v1.31.1
test "$("$BTHWANI_TS_OPENAPI" --version)" = v7.13.0
printf '%s  %s\n' '41f919f70f7cba5b06a5a28a8883b8656bfa9cc1e4c2690318246782c943ce69' "$BTHWANI_OAPI" | sha256sum -c -
printf '%s  %s\n' '34f8fe821e4a08b99f5e9fc2babf16857dd59a7177e727fdb7ba3f7238f5e981' "$BTHWANI_AIR" | sha256sum -c -

printf '%s\n' '=== locked dependency install ==='
lock="$(sha256sum pnpm-lock.yaml)"
CI=1 "$BTHWANI_PNPM" install --offline --frozen-lockfile --ignore-scripts --strict-peer-dependencies --store-dir "$BTHWANI_CACHE/pnpm-store"
test "$lock" = "$(sha256sum pnpm-lock.yaml)"
"$BTHWANI_NODE" infra/dev/check-workspace.cjs
"$BTHWANI_NODE" --test infra/dev/check-workspace.test.cjs
"$BTHWANI_NODE" --test tests/journeys/_shared/browser-launch.test.cjs tests/journeys/_shared/browser-coverage.test.cjs
"$BTHWANI_GO" test -count=1 infra/dev/gateway/main.go infra/dev/gateway/main_test.go
printf '%s\n' '=== validate SQL and regenerate contracts from owners ==='
(
 cd backend
 "$BTHWANI_GO" mod verify
 "$BTHWANI_GO" run -mod=readonly ./cmd/validate-contract contracts/http/openapi.json
 # Use the same isolated schema view as live development. The original
 # migrations remain intact for the locked database qualification below.
 SQLC="$BTHWANI_SQLC" python3 -B ../tools/generate-sqlc.py
 "$BTHWANI_OAPI" -generate types,std-http-server,spec -package httpapi -o internal/transport/httpapi/api.gen.go contracts/http/openapi.json
)
"$BTHWANI_TS_OPENAPI" backend/contracts/http/openapi.json -o packages/api-client/src/generated/api.generated.ts

printf '%s\n' '=== parallel Go build/test and Web export pipelines ==='
(
 (
  cd backend
  "$BTHWANI_GO" test -mod=readonly -count=1 ./...
  "$BTHWANI_GO" build -mod=readonly -o bthwani-api ./cmd/api
 )
 (
  cd tools/locked-migrate
  "$BTHWANI_GO" mod verify
  "$BTHWANI_GO" build -mod=readonly -o locked-migrate .
 )
) &
go_pid=$!

(
 sh tests/journeys/merchant-store-access/qualification/verify-client.sh
 NX_DAEMON=false NX_NO_CLOUD=true NX_NO_CLOUD_TELEMETRY=true NX_TUI=false \
  "$BTHWANI_PNPM" exec nx run-many -t build:web --parallel=2 --skip-nx-cache --outputStyle=static
 python3 -B -m unittest discover -s tests/journeys/merchant-store-access/qualification -p test_verify_native_bundles.py
 python3 -B -m unittest discover -s tests/journeys/merchant-store-access/qualification -p test_postman_evidence.py
) &
web_pid=$!

wait "$go_pid"
wait "$web_pid"

case "${BTHWANI_NATIVE_BUNDLES:-0}" in
 1) python3 -B tests/journeys/merchant-store-access/qualification/verify_native_bundles.py ;;
 0) printf '%s\n' 'NOT RUN optional native target exports (BTHWANI_NATIVE_BUNDLES unset or 0)' ;;
 *) printf '%s\n' 'BTHWANI_NATIVE_BUNDLES must be 0 or 1' >&2; exit 2 ;;
esac
export BTHWANI_LOCKED_MIGRATE="$PWD/tools/locked-migrate/locked-migrate"
printf '%s\n' '=== integrated real runtime verification ==='
if [ -n "${BTHWANI_BROWSER_COVERAGE_DIR:-}" ]; then
 "$BTHWANI_NODE" tests/journeys/_shared/browser-coverage.cjs --prepare
fi
python3 -B tests/journeys/merchant-store-access/qualification/verify_dev.py --with-journeys support,favorites
if [ -n "${BTHWANI_BROWSER_COVERAGE_DIR:-}" ]; then
 "$BTHWANI_NODE" tests/journeys/_shared/browser-coverage.cjs "$BTHWANI_BROWSER_COVERAGE_DIR/browser.lcov"
fi
test "$lock" = "$(sha256sum pnpm-lock.yaml)"
if [ -n "$(printenv BTHWANI_LIVE_WORKSPACE || true)" ]; then
 printf '%s\n' 'PASS one-command live session closed'
else
 printf '%s\n' 'PASS one-command source build and integrated runtime'
fi
