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
const { parseRideFareEstimate, rideFareEstimateOperations } = await import(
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

test('fare requests require a complete valid intermediate coordinate pair', async () => {
  const estimate = {vehicleClass:'economy',currency:'YER',distanceKm:3,baseFareMinor:50000,perKmRateMinor:25000,
    distanceFareMinor:75000,minimumFareMinor:80000,minimumApplied:false,estimatedTotalMinor:125000,isEstimate:true,
    basisSummary:'route',disclaimer:'estimate'};
  const calls=[];
  const operations=rideFareEstimateOperations({bounded:fn=>fn('signal'),writeHeaders:()=>({}),
    api:{POST:async(path,options)=>{calls.push({path,options});return {response:{ok:true},data:estimate};}}});
  const input={pickupLatitude:15,pickupLongitude:44,dropoffLatitude:15.01,dropoffLongitude:44.01};
  await operations.estimateRideFare({},input);
  await operations.estimateRideFare({},{...input,intermediateLatitude:15.02,intermediateLongitude:44.02});
  assert.equal(calls[1].options.body.intermediateLongitude,44.02);
  for (const bad of [{intermediateLatitude:15},{intermediateLongitude:44},{intermediateLatitude:91,intermediateLongitude:44},
    {intermediateLatitude:15,intermediateLongitude:NaN}]) {
    await assert.rejects(operations.estimateRideFare({},{...input,...bad}),{status:400});
  }
  assert.equal(calls.length,2);
});
