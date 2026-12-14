#!/bin/sh
# Compile and test shared client behavior and Merchant features at their owners.
set -eu
cd "$(dirname "$0")/../../../.."
out="$(mktemp -d "$PWD/apps/merchant/.client-test-XXXXXX")"
trap 'rm -r "$out"' EXIT HUP INT TERM
apps/merchant/node_modules/.bin/tsc --ignoreConfig --module Node16 --target ES2022 --strict --skipLibCheck --esModuleInterop --rootDir . --outDir "$out" packages/api-client/src/index.ts apps/merchant/src/features/stores/store-search.ts apps/merchant/src/features/auth/browser-session.ts packages/ui-expo/src/account-enrollment.ts
BTHWANI_CLIENT_TEST_OUTPUT="$out" "${BTHWANI_NODE:-node}" --test packages/api-client/src/product-client.test.cjs apps/merchant/src/features/stores/store-search.test.cjs apps/merchant/src/features/auth/browser-session.test.cjs packages/ui-expo/src/account-enrollment.test.cjs
