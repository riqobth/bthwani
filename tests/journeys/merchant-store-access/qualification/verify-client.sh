#!/bin/sh
# Compile and test shared client behavior and Merchant features at their owners.
set -eu
cd "$(dirname "$0")/../../../.."
out="$(mktemp -d "$PWD/packages/api-client/.client-test-XXXXXX")"
trap 'rm -r "$out"' EXIT HUP INT TERM
apps/merchant/node_modules/.bin/tsc --ignoreConfig --module Node16 --target ES2022 --strict --skipLibCheck --esModuleInterop --rootDir . --outDir "$out" packages/api-client/src/index.ts apps/merchant/src/features/catalog/catalog-input.ts apps/merchant/src/features/catalog/catalog-attempt.ts apps/merchant/src/features/stores/store-search.ts apps/merchant/src/features/auth/browser-session.ts packages/ui-expo/src/features/enrollment/account-enrollment.ts packages/ui-expo/src/features/delivery-board/board-polling.ts
# Resolve compiled consumers against the same emitted API client instance.
# A private package scope prevents Node self-reference to the source package.
printf '%s\n' '{"private":true,"type":"commonjs"}' > "$out/package.json"
mkdir -p "$out/node_modules/@bthwani/api-client"
printf '%s\n' '{"name":"@bthwani/api-client","main":"../../../packages/api-client/src/index.js"}' > "$out/node_modules/@bthwani/api-client/package.json"
BTHWANI_CLIENT_TEST_OUTPUT="$out" "${BTHWANI_NODE:-node}" --test packages/api-client/src/product-client.test.cjs apps/merchant/src/features/catalog/catalog-input.test.cjs apps/merchant/src/features/catalog/catalog-attempt.test.cjs apps/merchant/src/features/stores/store-search.test.cjs apps/merchant/src/features/auth/browser-session.test.cjs packages/ui-expo/src/features/enrollment/account-enrollment.test.cjs packages/ui-expo/src/features/delivery-board/board-polling.test.cjs

# Exercise the installed theme library and canonical design source, not a mock.
"${BTHWANI_NODE:-node}" --test packages/ui-expo/src/theme/config.test.cjs
