import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import test from "node:test";

registerHooks({
  resolve(specifier, context, nextResolve) {
    if (
      (specifier.startsWith("./") || specifier.startsWith("../")) &&
      !specifier.endsWith(".ts") &&
      !specifier.endsWith(".mjs") &&
      !specifier.endsWith(".js")
    ) {
      return nextResolve(`${specifier}.ts`, context);
    }
    return nextResolve(specifier, context);
  },
});

const {
  validPeakAssignReason,
  parseOperatorPeakDispatchCandidates,
  parseOperatorPeakAssignResult,
} = await import("./peak-dispatch.ts");

test("validPeakAssignReason enforces length and control characters", () => {
  assert.equal(validPeakAssignReason("ضغط ذروة في المنطقة الوسطى"), true);
  assert.equal(validPeakAssignReason("  ok  "), false);
  assert.equal(validPeakAssignReason("abc"), true);
  assert.equal(validPeakAssignReason("a".repeat(301)), false);
  assert.equal(validPeakAssignReason("bad\nreason"), false);
});

test("parseOperatorPeakDispatchCandidates accepts valid payload and rejects malformed ones", () => {
  const valid = {
    orderId: 42,
    revision: "3",
    deliverySource: "bthwani",
    deliveryStage: "offered",
    maxPeakActive: 3,
    candidates: [
      { captainId: 7, activeDeliveries: 1, peakCap: 3, availableSeconds: 1800 },
    ],
  };
  assert.deepEqual(parseOperatorPeakDispatchCandidates(valid), valid);
  assert.throws(() =>
    parseOperatorPeakDispatchCandidates({ ...valid, maxPeakActive: 4 }),
  );
  assert.throws(() =>
    parseOperatorPeakDispatchCandidates({
      ...valid,
      candidates: [
        { captainId: 7, activeDeliveries: 4, peakCap: 3, availableSeconds: 10 },
      ],
    }),
  );
});

test("parseOperatorPeakAssignResult requires peakOverride true and cap bounds", () => {
  const valid = {
    orderId: 42,
    revision: "4",
    captainId: 7,
    stage: "assigned",
    peakOverride: true,
    activeDeliveries: 2,
  };
  assert.deepEqual(parseOperatorPeakAssignResult(valid), valid);
  assert.throws(() =>
    parseOperatorPeakAssignResult({ ...valid, peakOverride: false }),
  );
  assert.throws(() =>
    parseOperatorPeakAssignResult({ ...valid, activeDeliveries: 4 }),
  );
});
