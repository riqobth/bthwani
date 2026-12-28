import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import ts from "typescript";

const dir = path.dirname(fileURLToPath(import.meta.url));
const src = fs.readFileSync(path.resolve(dir, "./captain-shifts.ts"), "utf8");
const { outputText } = ts.transpileModule(src, {
  compilerOptions: { module: ts.ModuleKind.ESNext, target: ts.ScriptTarget.ES2022 },
});
const stub = `
  class ServiceError extends Error { constructor(status) { super(String(status)); this.status = status; } }
  const record = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
  const storeId = (v) => typeof v === 'number' && Number.isSafeInteger(v) && v > 0;
`;
const code = outputText.replace(/import\s+\{[^}]+\}\s+from\s+["'][^"']+["'];?/g, "");
const { parseCaptainShift } = await import(
  `data:text/javascript;base64,${Buffer.from(`${stub}\n${code}`).toString("base64")}`
);

test("parseCaptainShift validates shift fields and state enum", () => {
  const shift = {
    id: 1,
    captainId: 902004,
    startsAt: "2026-12-28T08:00:00Z",
    endsAt: "2026-12-28T16:00:00Z",
    state: "scheduled",
    note: "وردية صباحية",
    createdBy: 909771,
    revision: 1,
    createdAt: "2026-12-28T07:00:00Z",
    updatedAt: "2026-12-28T07:00:00Z",
  };
  assert.deepEqual(parseCaptainShift(shift), shift);
  assert.throws(() => parseCaptainShift({ ...shift, state: "invalid" }));
});
