import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import ts from "typescript";

const dir = path.dirname(fileURLToPath(import.meta.url));
const src = fs.readFileSync(path.resolve(dir, "./captain-join.ts"), "utf8");
const { outputText } = ts.transpileModule(src, {
  compilerOptions: { module: ts.ModuleKind.ESNext, target: ts.ScriptTarget.ES2022 },
});
const stub = `
  class ServiceError extends Error { constructor(status) { super(String(status)); this.status = status; } }
  const record = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
  const storeId = (v) => typeof v === 'number' && Number.isSafeInteger(v) && v > 0;
`;
const code = outputText.replace(/import\s+\{[^}]+\}\s+from\s+["'][^"']+["'];?/g, "");
const { parseCaptainJoinReceipt, parseCaptainJoinRequest } = await import(
  `data:text/javascript;base64,${Buffer.from(`${stub}\n${code}`).toString("base64")}`
);

test("parseCaptainJoinReceipt validates receipt shape", () => {
  const receipt = parseCaptainJoinReceipt({
    id: 12,
    status: "new",
    createdAt: "2026-12-29T00:00:00Z",
    nextStep: "awaiting_operations_review",
  });
  assert.equal(receipt.id, 12);
  assert.equal(receipt.status, "new");
  assert.throws(() =>
    parseCaptainJoinReceipt({
      id: 12,
      status: "new",
      createdAt: "2026-12-29T00:00:00Z",
      nextStep: "activate_now",
    }),
  );
});

test("parseCaptainJoinRequest validates attempts and enums", () => {
  const req = parseCaptainJoinRequest({
    id: 5,
    fullName: "خالد المنصور",
    phone: "777000111",
    city: "صنعاء",
    vehicleType: "motorcycle",
    requestedService: "delivery",
    experienceNote: "سنتان في التوصيل",
    purposeAcknowledged: true,
    status: "contacted",
    revision: 2,
    decidedByPersonId: null,
    decidedAt: null,
    decisionNote: null,
    createdAt: "2026-12-29T00:00:00Z",
    updatedAt: "2026-12-29T00:05:00Z",
    contactAttempts: [
      {
        id: 1,
        operatorPersonId: 3,
        channel: "phone",
        outcome: "answered",
        note: "تم شرح الخطوة التالية",
        createdAt: "2026-12-29T00:05:00Z",
      },
    ],
  });
  assert.equal(req.contactAttempts.length, 1);
  assert.equal(req.revision, 2);
  assert.throws(() => parseCaptainJoinRequest({...req,requestedService:"both"}));
  assert.equal(parseCaptainJoinRequest({...req,requestedService:null}).requestedService,null);
  assert.throws(() =>
    parseCaptainJoinRequest({
      ...req,
      vehicleType: "airplane",
    }),
  );
});
