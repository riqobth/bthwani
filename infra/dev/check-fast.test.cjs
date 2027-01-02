const assert = require("node:assert/strict");
const { execFileSync } = require("node:child_process");
const { mkdtempSync, rmSync, writeFileSync } = require("node:fs");
const { tmpdir } = require("node:os");
const { join } = require("node:path");
const test = require("node:test");
const { collectChangedFiles, planChecks } = require("./check-fast.cjs");
const { filenameConventionViolation, importViolation } = require("./check-workspace.cjs");

const ids = (files) => planChecks(files).map((step) => step.id);

test("workspace changes run affected or full unit suites owned by project manifests", () => {
  for (const file of [
    "apps/merchant/src/features/inventory/merchant-stock-readback.ts",
    "apps/customer/src/features/transport/transport-locations.ts",
    "packages/api-client/src/transport/request.ts",
    "packages/ui/src/expo/theme/provider.tsx",
  ]) {
    const step = planChecks([file]).find((step) => step.id === "workspace-unit-tests");
    assert.ok(step, file);
    assert.deepEqual(step.args, ["exec", "nx", "affected", "-t", "check:unit", "--base=main"]);
  }
  for (const file of [
    "pnpm-lock.yaml",
    "infra/dev/check-fast.cjs",
    "backend/contracts/http/openapi.json",
  ]) {
    const step = planChecks([file]).find((step) => step.id === "workspace-unit-tests");
    assert.ok(step, file);
    assert.deepEqual(step.args, ["exec", "nx", "run-many", "-t", "check:unit"]);
  }
});

test("backend changes run Go tests", () => {
  const step = planChecks(["backend/internal/transport/httpapi/request_test.go"])
    .find((step) => step.id === "go-test");
  assert.ok(step);
  assert.equal(step.args[0], "test");
});

test("live build changes run development source tests", () => {
  for (const file of ["infra/dev/build.py", "infra/dev/build_artifacts.py", "infra/dev/test_build_artifacts.py",
    "infra/dev/lifecycle.py", "infra/dev/test_lifecycle.py", "infra/dev/docker_tests.py",
    "infra/dev/test_docker_tests.py", "infra/dev/live.py", "infra/dev/live_api.py",
    "infra/dev/test_live_api.py", "infra/dev/sql_sources.py", "infra/dev/test_sql_sources.py"])
    assert.ok(ids([file]).includes("dev-python-tests"), file);
});

test("database changes run their local integration and generated binding checks", () => {
  for (const file of [
    "backend/database/migrations/99999_example.sql",
    "backend/database/migrations.sha256",
    "tools/verify-database.py",
    "tools/locked-migrate/main.go",
    "backend/internal/modules/finance/testdata/payment_readback_verify.sql",
  ]) assert.ok(ids([file]).includes("database-integration"), file);
  for (const file of [
    "backend/database/migrations/99999_example.sql",
    "backend/sqlc.yaml", "backend/sqlc-version",
    "backend/internal/modules/finance/internal/queries/query.sql",
    "tools/generate-sqlc.py",
  ]) assert.ok(ids([file]).includes("sqlc-bindings"), file);
  assert.ok(!ids(["docs/PRODUCT.md"]).includes("database-integration"));
  assert.ok(!ids(["backend/internal/modules/finance/testdata/payment_readback_verify.sql"]).includes("workspace"));
});

test("market and schema changes verify isolated market initialization", () => {
  for (const file of ["infra/dev/demo/market.sql", "infra/dev/demo/delivery.sql",
    "infra/dev/demo/captain-tip.sql", "infra/dev/demo/captain-shift.sql",
    "infra/dev/demo/ride-rating-appeal.sql", "infra/dev/demo/ride-offers.sql", "infra/dev/demo/new-scenario.sql",
    "infra/dev/synthetic_accounts.py", "infra/dev/live.py", "infra/dev/verify-market.py",
    "backend/database/migrations/99999_example.sql"])
    assert.ok(ids([file]).includes("market-integration"), file);
});

test("documentation changes do not run workspace unit tests", () => {
  assert.deepEqual(ids(["docs/PRODUCT.md"]), ["docs"]);
});

test("collects literal paths from the branch, index and working tree", (t) => {
  const cwd = mkdtempSync(join(tmpdir(), "bthwani-check-selection-"));
  t.after(() => rmSync(cwd, { recursive: true, force: true }));
  const git = (...args) => execFileSync("git", args, { cwd, stdio: "pipe" });
  git("init", "-q");
  git("config", "user.name", "Check Selection");
  git("config", "user.email", "check-selection@example.invalid");
  for (const name of ["old-branch.ts", "old-index.ts", "deleted.ts", "edited.ts"]) {
    writeFileSync(join(cwd, name), name);
  }
  git("add", ".");
  git("commit", "-qm", "base");
  const base = git("rev-parse", "HEAD").toString().trim();
  git("mv", "old-branch.ts", "ملف الفرع.ts");
  git("commit", "-qm", "branch move");
  git("mv", "old-index.ts", "ملف المرحلة.ts");
  rmSync(join(cwd, "deleted.ts"));
  for (const name of ["edited.ts", "ملف\nمحلي.ts"]) {
    writeFileSync(join(cwd, name), "local change");
  }
  assert.deepEqual(collectChangedFiles(base, cwd), [
    "deleted.ts", "edited.ts", "old-branch.ts", "old-index.ts",
    "ملف\nمحلي.ts", "ملف الفرع.ts", "ملف المرحلة.ts",
  ]);
});

test("filename convention rejects camelCase outside use* hooks", () => {
  assert.ok(filenameConventionViolation("apps/operator/src/features/fleet/vehicleLabels.ts"));
  assert.ok(filenameConventionViolation("apps/captain/src/features/fleet/assignmentBinding.tsx"));
  assert.equal(filenameConventionViolation("apps/captain/src/features/fleet/AssignmentBinding.tsx"), undefined);
  assert.equal(filenameConventionViolation("apps/operator/src/features/fleet/vehicle-labels.ts"), undefined);
  assert.equal(filenameConventionViolation("apps/merchant/src/features/orders/useMerchantOrders.ts"), undefined);
  assert.equal(filenameConventionViolation("apps/operator/src/vite-env.d.ts"), undefined);
});

test("dev Go tooling and locked-migrate changes select their real Go build checks", () => {
  assert.deepEqual(ids(["infra/dev/gateway/main.go"]), ["gateway-build", "gateway-tests"]);
  assert.deepEqual(ids(["infra/dev/local-bridge/main.go"]), ["local-bridge-build"]);
  assert.deepEqual(ids(["infra/dev/identity/mail-sink.go"]), ["mail-sink-build"]);
  const migrateIds = ids(["tools/locked-migrate/main.go"]);
  assert.ok(migrateIds.includes("locked-migrate-build"));
  assert.ok(migrateIds.includes("locked-migrate-compile"));
  assert.ok(migrateIds.includes("database-integration"));
  assert.ok(!migrateIds.includes("locked-migrate-syntax"));
});

test("CI scope changes run ci-gate-tests without duplicating ci-scope-tests", () => {
  const scopeIds = ids(["infra/ci/scope.py"]);
  assert.ok(scopeIds.includes("ci-gate-tests"));
  assert.ok(!scopeIds.includes("ci-scope-tests"));
});

test("OpenAPI contract and binding changes trigger openapi-bindings", () => {
  for (const file of [
    "backend/contracts/http/openapi.json",
    "backend/internal/transport/httpapi/api.gen.go",
    "packages/api-client/src/generated/api.generated.ts",
    "tools/check-openapi-bindings.py",
  ]) assert.ok(ids([file]).includes("openapi-bindings"), file);
});

test("Operator and shared UI cannot reach Expo components", () => {
  const ui = {name:"@bthwani/ui",kind:"packages",dir:"/workspace/packages/ui",manifest:{
    dependencies:{react:"19.3.0"},exports:{"./components":"./src/expo/components.tsx",
      "./shared/appearance-preview":"./src/shared/appearance/preview.ts"}
  }};
  const operator = {name:"@bthwani/operator",kind:"apps",dir:"/workspace/apps/operator",
    manifest:{dependencies:{"@bthwani/ui":"workspace:*"}}};
  const units = new Map([[ui.name,ui],[operator.name,operator]]);
  const operatorFile = "/workspace/apps/operator/src/main.tsx";
  const sharedFile = "/workspace/packages/ui/src/shared/appearance/preview.ts";
  assert.equal(importViolation(operator,operatorFile,"@bthwani/ui/shared/appearance-preview",units),undefined);
  assert.match(importViolation(operator,operatorFile,"@bthwani/ui/components",units),/platform-independent/);
  assert.equal(importViolation(ui,sharedFile,"react",units),undefined);
  assert.equal(importViolation(ui,sharedFile,"../formatting/product-date-time",units),undefined);
  assert.match(importViolation(ui,sharedFile,"../../expo/components",units),/independent/);
  for (const spec of ["react-native","expo","@expo/ui","@bthwani/ui/components"])
    assert.match(importViolation(ui,sharedFile,spec,units),/shared UI/);
});
