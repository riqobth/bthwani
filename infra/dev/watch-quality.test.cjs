const { test } = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const { isSource, watchFiles } = require("./watch-quality.cjs");
const { planChecks } = require("./check-fast.cjs");

test("generated and dependency files are never formatted", () => {
  assert.equal(isSource("src/Panel.tsx"), true);
  assert.equal(isSource("src/handler.go"), true);
  for (const file of [
    "src/generated/api.ts",
    "src/api.gen.go",
    "src/query.sql.go",
    "src/node_modules/pkg/index.js",
    "src/style.css",
  ]) {
    assert.equal(isSource(file), false, file);
  }
});

test("watch only processes saved files, without rewriting initial content", async () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), "bthwani-watch-test-"));
  const file = path.join(root, "example.ts");
  fs.writeFileSync(file, "const value=1");
  let watcher;
  try {
    let timeout;
    const observed = new Promise((resolve, reject) => {
      timeout = setTimeout(
        () => reject(new Error("save was not observed")),
        5000,
      );
      watcher = watchFiles([root], resolve);
    });
    fs.writeFileSync(file, "const value=2");
    assert.equal(await observed, file);
    clearTimeout(timeout);
    assert.equal(fs.readFileSync(file, "utf8"), "const value=2");
  } finally {
    watcher?.close();
    fs.rmSync(root, { recursive: true, force: true });
  }
});

test("quality changes select the watcher tests without broad product checks", () => {
  const checks = planChecks(["infra/dev/watch-quality.cjs"]);
  assert.ok(checks.some((check) => check.id === "quality-test"));
  assert.ok(
    !checks.some((check) =>
      ["typecheck", "client", "go-test"].includes(check.id),
    ),
  );
});
