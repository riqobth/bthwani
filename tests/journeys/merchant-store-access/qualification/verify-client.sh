#!/bin/sh
# Compile and test shared client behavior and Merchant features at their owners.
set -eu
cd "$(dirname "$0")/../../../.."
mode="${1:-all}"
case "$mode" in
    all|client|theme) ;;
    *) echo 'usage: verify-client.sh [all|client|theme]' >&2; exit 2 ;;
esac
# Native Node LCOV uses the emitted source maps to identify the original TS files.
run_tests() {
    report="$1"; shift
    if [ -n "${BTHWANI_COVERAGE_DIR:-}" ]; then
        mkdir -p "$BTHWANI_COVERAGE_DIR"
        "${BTHWANI_NODE:-node}" --enable-source-maps --test --experimental-test-coverage \
            --test-reporter=spec --test-reporter-destination=stdout \
            --test-reporter=lcov --test-reporter-destination="$BTHWANI_COVERAGE_DIR/$report.lcov" "$@"
    else
        "${BTHWANI_NODE:-node}" --test "$@"
    fi
}
if [ "$mode" != theme ]; then
    out="$(mktemp -d "$PWD/packages/api-client/.client-test-XXXXXX")"
    trap 'rm -r "$out"' EXIT HUP INT TERM
    apps/merchant/node_modules/.bin/tsc --ignoreConfig --module Node16 --target ES2022 --strict --skipLibCheck --esModuleInterop --rootDir . --sourceMap --outDir "$out" packages/api-client/src/index.ts apps/captain/src/features/delivery/stop-location.ts apps/merchant/src/features/catalog/catalog-attempt.ts apps/merchant/src/features/inventory/stock-transfer-slot.ts apps/merchant/src/features/catalog/fixed-pack.ts apps/merchant/src/features/catalog/catalog-document.ts apps/customer/src/features/cart/cart.ts apps/customer/src/features/cart/cart-checkpoint.ts apps/customer/src/features/checkout/basket-review.ts apps/customer/src/features/checkout/basket-review-flow.ts apps/customer/src/features/discovery/store-search.ts apps/customer/src/features/discovery/offer-search.ts apps/merchant/src/features/stores/store-search.ts apps/merchant/src/features/auth/browser-session.ts packages/ui-expo/src/features/enrollment/account-enrollment.ts packages/ui-expo/src/features/delivery-board/board-polling.ts packages/ui-expo/src/features/dev-session-state.ts packages/ui-expo/src/features/foreground-alerts/alert-state.ts packages/ui-expo/src/date-time/format.ts
    # Resolve compiled consumers against the same emitted API client instance.
    # A private package scope prevents Node self-reference to the source package.
    printf '%s\n' '{"private":true,"type":"commonjs"}' > "$out/package.json"
    mkdir -p "$out/node_modules/@bthwani/api-client"
    printf '%s\n' '{"name":"@bthwani/api-client","main":"../../../packages/api-client/src/index.js"}' > "$out/node_modules/@bthwani/api-client/package.json"
    export BTHWANI_CLIENT_TEST_OUTPUT="$out"
    run_tests client packages/api-client/src/delivery-code.test.cjs apps/captain/src/features/delivery/stop-location.test.cjs packages/api-client/src/product-client.test.cjs packages/api-client/src/integer-input.test.cjs apps/merchant/src/features/catalog/catalog-attempt.test.cjs apps/merchant/src/features/inventory/stock-transfer-slot.test.cjs apps/merchant/src/features/catalog/fixed-pack.test.cjs apps/merchant/src/features/catalog/catalog-document.test.cjs apps/customer/src/features/cart/cart.test.cjs apps/customer/src/features/cart/cart-checkpoint.test.cjs apps/customer/src/features/checkout/basket-review.test.cjs apps/customer/src/features/checkout/basket-review-flow.test.cjs apps/customer/src/features/discovery/store-search.test.cjs apps/customer/src/features/discovery/offer-search.test.cjs apps/merchant/src/features/stores/store-search.test.cjs apps/merchant/src/features/auth/browser-session.test.cjs packages/ui-expo/src/features/enrollment/account-enrollment.test.cjs packages/ui-expo/src/features/delivery-board/board-polling.test.cjs packages/ui-expo/src/features/dev-session-state.test.cjs packages/ui-expo/src/features/foreground-alerts/alert-state.test.cjs packages/ui-expo/src/date-time/format.test.cjs

fi

if [ "$mode" != client ]; then
    # Verify contrast and canonical product-owned theme semantics.
    run_tests theme packages/brand/src/fonts.test.cjs packages/design-tokens/src/tokens.test.cjs apps/operator/src/ui/theme.test.cjs
fi
