import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import ts from "typescript";

const dir = path.dirname(fileURLToPath(import.meta.url));
const src = fs.readFileSync(path.resolve(dir, "store-appearance-value.ts"), "utf8");
const { outputText } = ts.transpileModule(src, {
  compilerOptions: {
    module: ts.ModuleKind.ESNext,
    target: ts.ScriptTarget.ES2022,
  },
});
const {
  allowedStoreSections,
  validStoreAppearance,
  moveStoreSection,
  toggleStoreSection,
  storeSections,
} = await import(
  `data:text/javascript;base64,${Buffer.from(outputText).toString("base64")}`
);

test("validStoreAppearance accepts expanded unique ordered section subsets", () => {
  assert.equal(validStoreAppearance({ template: "classic", accent: "#0B5FFF" }), true);
  assert.equal(
    validStoreAppearance({ template: "featured", accent: "#0B5FFF", sections: ["hero", "trust", "categories", "on_sale", "latest", "campaigns", "bundles"] }),
    true,
  );
  assert.equal(validStoreAppearance({ template: "classic", accent: "#0B5FFF", sections: [] }), false);
  assert.equal(validStoreAppearance({ template: "classic", accent: "#0B5FFF", sections: ["hero", "hero"] }), false);
  assert.equal(validStoreAppearance({ template: "classic", accent: "#0B5FFF", sections: ["unknown"] }), false);
  assert.equal(allowedStoreSections.length, 7);
});

test("toggleStoreSection and moveStoreSection preserve non-empty unique order", () => {
  const base = { template: "classic", accent: "#0B5FFF" };
  const added = toggleStoreSection(base, "hero");
  assert.deepEqual(storeSections(added), ["campaigns", "bundles", "hero"]);
  const moved = moveStoreSection(added, "hero", -1);
  assert.deepEqual(storeSections(moved), ["campaigns", "hero", "bundles"]);
  const removed = toggleStoreSection(moved, "campaigns");
  assert.deepEqual(storeSections(removed), ["hero", "bundles"]);
  const onlyOne = toggleStoreSection(removed, "hero");
  assert.deepEqual(storeSections(onlyOne), ["bundles"]);
  const cannotEmpty = toggleStoreSection(onlyOne, "bundles");
  assert.deepEqual(storeSections(cannotEmpty), ["bundles"]);
});
