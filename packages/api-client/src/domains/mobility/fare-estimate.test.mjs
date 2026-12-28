import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import ts from "typescript";

const dir = path.dirname(fileURLToPath(import.meta.url));
const src = fs.readFileSync(path.resolve(dir, "./fare-estimate.ts"), "utf8");
const { outputText } = ts.transpileModule(src, {
  compilerOptions: { module: ts.ModuleKind.ESNext, target: ts.ScriptTarget.ES2022 },
});
const stub = `
  class ServiceError extends Error { constructor(status) { super(String(status)); this.status = status; } }
  const record = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
`;
const code = outputText.replace(/import\s+\{[^}]+\}\s+from\s+["'][^"']+["'];?/g, "");
const { parseRideFareEstimate } = await import(
  `data:text/javascript;base64,${Buffer.from(`${stub}\n${code}`).toString("base64")}`
);

test("parseRideFareEstimate requires isEstimate=true and valid breakdown", () => {
  const est = {
    vehicleClass: "economy",
    currency: "YER",
    distanceKm: 3.34,
    baseFareMinor: 50000,
    perKmRateMinor: 25000,
    distanceFareMinor: 83500,
    minimumFareMinor: 80000,
    minimumApplied: false,
    estimatedTotalMinor: 133500,
    isEstimate: true,
    basisSummary: "تعرفة أساسية + 3.34 كم × سعر الكيلومتر",
    disclaimer: "الأجرة تقديرية قبل اختيار عرض الكابتن.",
  };
  assert.deepEqual(parseRideFareEstimate(est), est);
  assert.throws(() => parseRideFareEstimate({ ...est, isEstimate: false }));
});
