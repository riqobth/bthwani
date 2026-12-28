import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import ts from "typescript";

const dir = path.dirname(fileURLToPath(import.meta.url));
const src = fs.readFileSync(path.resolve(dir, "./dispatch-radius.ts"), "utf8");
const { outputText } = ts.transpileModule(src, {
  compilerOptions: { module: ts.ModuleKind.ESNext, target: ts.ScriptTarget.ES2022 },
});
const stub = `
  class ServiceError extends Error { constructor(status) { super(String(status)); this.status = status; } }
  const record = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
  const storeId = (v) => typeof v === 'number' && Number.isSafeInteger(v) && v > 0;
`;
const code = outputText.replace(/import\s+\{[^}]+\}\s+from\s+["'][^"']+["'];?/g, "");
const { parseDispatchRadiusState } = await import(
  `data:text/javascript;base64,${Buffer.from(`${stub}\n${code}`).toString("base64")}`
);

test("parseDispatchRadiusState validates radius ring and candidates", () => {
  const state = {
    orderId: 902002,
    baseRadiusMeters: 2000,
    stepMeters: 1500,
    maxRadiusMeters: 10000,
    expansionStep: 1,
    currentRadiusMeters: 3500,
    atMaxRadius: false,
    lastExpandedAt: "2026-12-28T10:00:00Z",
    revision: 2,
    matchedCaptainCount: 1,
    candidates: [{ captainId: 902004, distanceMeters: 2800 }],
  };
  assert.deepEqual(parseDispatchRadiusState(state), state);
  assert.throws(() => parseDispatchRadiusState({ ...state, revision: 0 }));
});
