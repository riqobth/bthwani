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
expo_maps=
vite_maps=
if [ -n "${BTHWANI_BROWSER_COVERAGE_DIR:-}" ]; then
 expo_maps='--source-maps external'
 vite_maps='--sourcemap'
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
 # Generate validates the SQL; dev also compares the emitted files to the snapshot.
 "$BTHWANI_SQLC" generate
 "$BTHWANI_OAPI" -generate types,std-http-server,spec -package httpapi -o internal/transport/httpapi/api.gen.go contracts/http/openapi.json
 "$BTHWANI_GO" test -mod=readonly -count=1 ./...
 "$BTHWANI_GO" build -mod=readonly -o bthwani-api ./cmd/api
)
"$BTHWANI_TS_OPENAPI" backend/contracts/http/openapi.json -o packages/api-client/src/generated/api.generated.ts
(cd apps/merchant; node_modules/.bin/tsc --noEmit -p tsconfig.json)
sh tests/journeys/merchant-store-access/qualification/verify-client.sh
for role in customer captain; do
 (cd "apps/$role"; node_modules/.bin/tsc --noEmit -p tsconfig.json
  CI=1 node_modules/.bin/expo export --platform web $expo_maps --output-dir dist)
done
(cd apps/operator; node_modules/.bin/tsc --noEmit -p tsconfig.json
 CI=1 node_modules/.bin/vite build $vite_maps)
printf '%s\n' '=== actual Web export ==='
(cd apps/merchant; CI=1 node_modules/.bin/expo export --platform web $expo_maps --output-dir dist)
printf '%s\n' '=== native bundle verification checks ==='
python3 -B -m unittest discover -s tests/journeys/merchant-store-access/qualification -p test_verify_native_bundles.py
python3 -B -m unittest discover -s tests/journeys/merchant-store-access/qualification -p test_postman_evidence.py
case "${BTHWANI_NATIVE_BUNDLES:-0}" in
 1) python3 -B tests/journeys/merchant-store-access/qualification/verify_native_bundles.py ;;
 0) printf '%s\n' 'NOT RUN optional native target exports (BTHWANI_NATIVE_BUNDLES unset or 0)' ;;
 *) printf '%s\n' 'BTHWANI_NATIVE_BUNDLES must be 0 or 1' >&2; exit 2 ;;
esac
printf '%s\n' '=== native locked migration executor ==='
(
 cd tools/locked-migrate
 "$BTHWANI_GO" mod verify
 "$BTHWANI_GO" build -mod=readonly -o locked-migrate .
)
export BTHWANI_LOCKED_MIGRATE="$PWD/tools/locked-migrate/locked-migrate"
printf '%s\n' '=== integrated real runtime verification ==='
if [ -n "${BTHWANI_BROWSER_COVERAGE_DIR:-}" ]; then
 "$BTHWANI_NODE" tests/journeys/_shared/browser-coverage.cjs --prepare
fi
python3 -B tests/journeys/merchant-store-access/qualification/verify_dev.py
python3 -B tests/journeys/merchant-store-access/qualification/verify_dev.py --support-only
python3 -B tests/journeys/merchant-store-access/qualification/verify_dev.py --favorites-only
if [ -n "${BTHWANI_BROWSER_COVERAGE_DIR:-}" ]; then
 "$BTHWANI_NODE" tests/journeys/_shared/browser-coverage.cjs "$BTHWANI_BROWSER_COVERAGE_DIR/browser.lcov"
fi
test "$lock" = "$(sha256sum pnpm-lock.yaml)"
if [ -n "$(printenv BTHWANI_LIVE_WORKSPACE || true)" ]; then
 printf '%s\n' 'PASS one-command live session closed'
else
 printf '%s\n' 'PASS one-command source build and integrated runtime'
fi
