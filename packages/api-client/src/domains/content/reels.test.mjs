import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import ts from "typescript";

const dir = path.dirname(fileURLToPath(import.meta.url));
const src = fs.readFileSync(path.resolve(dir, "./reels.ts"), "utf8");
const { outputText } = ts.transpileModule(src, {
  compilerOptions: { module: ts.ModuleKind.ESNext, target: ts.ScriptTarget.ES2022 },
});
const stub = `
  class ServiceError extends Error { constructor(status) { super(String(status)); this.status = status; } }
  const record = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
  const storeId = (v) => typeof v === 'number' && Number.isSafeInteger(v) && v > 0;
`;
const code = outputText.replace(/import\s+\{[^}]+\}\s+from\s+["'][^"']+["'];?/g, "");
const { parsePublicDiscoveryReel, parseManagedDiscoveryReel, reelOperations } = await import(
  `data:text/javascript;base64,${Buffer.from(`${stub}\n${code}`).toString("base64")}`
);

const sampleHex = "a".repeat(64);
const samplePublic = {
  id: 1,
  origin: "operator",
  storeId: 2,
  storeName: "سوق الحي",
  targetType: "store",
  targetId: 2,
  title: "جولة سريعة في المتجر",
  description: "أحدث المنتجات",
  videoSha256: sampleHex,
  coverSha256: null,
  status: "published",
  sortOrder: 10,
  startsAt: null,
  endsAt: null,
  publishedAt: "2026-12-29T00:00:00Z",
  createdAt: "2026-12-29T00:00:00Z",
  updatedAt: "2026-12-29T00:00:00Z",
};

test("parsePublicDiscoveryReel validates digests and enums", () => {
  assert.equal(parsePublicDiscoveryReel(samplePublic).id, 1);
  assert.equal(parsePublicDiscoveryReel({ ...samplePublic, targetType: "reservation_offer" }).targetType, "reservation_offer");
  assert.throws(() => parsePublicDiscoveryReel({ ...samplePublic, videoSha256: "bad" }));
  assert.throws(() => parsePublicDiscoveryReel({ ...samplePublic, targetType: "invalid" }));
});

test("parseManagedDiscoveryReel requires review metadata", () => {
  const managed = {
    ...samplePublic,
    rightsReference: "local-demo-rights",
    rightsConfirmed: true,
    submittedByPersonId: 5,
    reviewedByPersonId: 5,
    reviewedAt: "2026-12-29T00:00:00Z",
    reviewNote: null,
    revision: 1,
    destinationEligible: true,
    reservationOfferTitle: null,
  };
  assert.equal(parseManagedDiscoveryReel(managed).destinationEligible, true);
  assert.throws(() => parseManagedDiscoveryReel({ ...managed, revision: 0 }));
});

test("public Reel reads require an explicit unique service target scope", async () => {
  const calls = [];
  const operations = reelOperations({
    api: { GET: async (...args) => { calls.push(args); return { response: { ok: true }, data: [samplePublic] }; } },
    apiUrl: "http://test.invalid",
    headers: () => ({}),
    writeHeaders: () => ({}),
    bounded: (run) => run(new AbortController().signal),
  });
  await operations.listPublishedReels(["store", "offer"], 7);
  assert.deepEqual(calls[0][1].params.query, { limit: 7, targetTypes: ["store", "offer"] });
  await assert.rejects(operations.listPublishedReels([], 20), { status: 400 });
  await assert.rejects(operations.listPublishedReels(["store", "store"], 20), { status: 400 });
  assert.equal(calls.length, 1);
});
