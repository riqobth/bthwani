import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import ts from "typescript";

const dir = path.dirname(fileURLToPath(import.meta.url));
const src = fs.readFileSync(path.resolve(dir, "./location-freshness.ts"), "utf8");
const { outputText } = ts.transpileModule(src, {
  compilerOptions: { module: ts.ModuleKind.ESNext, target: ts.ScriptTarget.ES2022 },
});
const stub = `
  class ServiceError extends Error { constructor(status) { super(String(status)); this.status = status; } }
  const record = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
  const storeId = (v) => typeof v === 'number' && Number.isSafeInteger(v) && v > 0;
`;
const code = outputText.replace(/import\s+\{[^}]+\}\s+from\s+["'][^"']+["'];?/g, "");
const {
  parseCaptainFreshnessStatus,
  parseStaleCaptainEvaluation,
  validThresholdMinutes,
} = await import(
  `data:text/javascript;base64,${Buffer.from(`${stub}\n${code}`).toString("base64")}`
);

test("parseCaptainFreshnessStatus and parseStaleCaptainEvaluation validate payloads", () => {
  const row = {
    captainId: 902004,
    active: true,
    available: true,
    lastHeartbeatAt: "2026-12-28T10:00:00Z",
    ageMinutes: 42,
    thresholdMinutes: 15,
    isStale: true,
    staleLocationExcluded: true,
    staleLocationAlertedAt: "2026-12-28T10:42:00Z",
  };
  const evalOut = {
    evaluatedAt: "2026-12-28T10:42:00Z",
    thresholdMinutes: 15,
    newlyExcludedCount: 1,
    totalExcludedCount: 1,
    captains: [row],
  };
  assert.deepEqual(parseCaptainFreshnessStatus(row), row);
  assert.deepEqual(parseStaleCaptainEvaluation(evalOut), evalOut);
  assert.throws(() => parseCaptainFreshnessStatus({ ...row, thresholdMinutes: 0 }));
  assert.equal(validThresholdMinutes(15), true);
  assert.equal(validThresholdMinutes(121), false);
});
