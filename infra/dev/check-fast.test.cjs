const assert = require("node:assert/strict");
const test = require("node:test");
const { planChecks } = require("./check-fast.cjs");

const ids = (files) => planChecks(files).map((step) => step.id);

test("merchant recovery changes run the command tests", () => {
  assert.ok(ids(["apps/merchant/src/features/inventory/merchant-stock-readback.ts"]).includes("merchant-command-tests"));
  assert.ok(
    ids(["apps/merchant/src/features/command-slot.ts"]).includes(
      "merchant-command-tests",
    ),
  );
  assert.ok(
    ids([
      "apps/merchant/src/features/inventory/lot-count-slot.test.mjs",
    ]).includes("merchant-command-tests"),
  );
  assert.ok(
    ids(["apps/merchant/src/features/catalog/SharedCataloguePicker.tsx"]).includes(
      "merchant-command-tests",
    ),
  );
  assert.ok(
    ids(["packages/api-client/src/operations/variable-offers.ts"]).includes(
      "merchant-command-tests",
    ),
  );
});

test("backend changes run Go tests", () => {
  const steps = planChecks([
    "backend/internal/transport/httpapi/request_test.go",
  ]);
  const step = steps.find((value) => value.id === "go-test");
  assert.ok(step);
  assert.equal(step.args[0], "test");
});

test("API validation and operations run contract tests", () => {
  assert.ok(ids(["packages/api-client/src/validation/geography.ts"]).includes("api-validation-tests"));
  assert.ok(ids(["packages/api-client/src/operations/discovery.ts"]).includes("api-validation-tests"));
  assert.ok(!ids(["docs/PRODUCT.md"]).includes("api-validation-tests"));
});

test("documentation changes do not run unrelated command tests", () => {
  assert.ok(!ids(["docs/PRODUCT.md"]).includes("merchant-command-tests"));
});

test("transport location changes run the shared journey tests", () => {
  assert.ok(ids(["apps/customer/src/features/mobility/RidesPanel.tsx"]).includes("transport-location-tests"));
  assert.ok(ids(["apps/customer/src/features/logistics/ParcelsPanel.tsx"]).includes("transport-location-tests"));
  assert.ok(ids(["apps/customer/src/features/transport/transport-locations.ts"]).includes("transport-location-tests"));
  assert.ok(ids(["apps/customer/src/features/transport/TransportAreaStatus.tsx"]).includes("transport-location-tests"));
});
