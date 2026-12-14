#!/bin/sh
# Compile and test the actual Merchant client using existing pinned dependencies.
set -eu
cd "$(dirname "$0")/.."
out="$(mktemp -d "$PWD/.client-test-XXXXXX")"
trap 'rm -r "$out"' EXIT HUP INT TERM
node_modules/.bin/tsc --ignoreConfig --module Node16 --target ES2022 --strict --skipLibCheck --esModuleInterop --rootDir ../.. --outDir "$out" ../../packages/api-client/src/index.ts src/features/stores/store-search.ts src/features/auth/browser-session.ts ../../packages/ui-expo/src/account-enrollment.ts
BTHWANI_CLIENT_TEST_OUTPUT="$out/apps/merchant/src" "${BTHWANI_NODE:-node}" --test test/merchant.test.cjs test/store-search.test.cjs test/browser-session.test.cjs test/account-enrollment.test.cjs
