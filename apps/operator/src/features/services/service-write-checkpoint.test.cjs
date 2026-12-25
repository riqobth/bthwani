const {test, beforeEach} = require("node:test");
const assert = require("node:assert/strict");
const {
  policyCheckpoint, quoteCheckpoint, reconcilePolicy, reconcileQuote, validServiceCheckpoint,
  checkpointKey, savedCheckpoints, saveCheckpoint, removeCheckpoint,
} = require("./service-write-checkpoint.ts");

class Storage {
  constructor() { this.values = new Map(); }
  get length() { return this.values.size; }
  key(i) { return [...this.values.keys()][i] ?? null; }
  getItem(k) { return this.values.get(k) ?? null; }
  setItem(k, v) { this.values.set(k, String(v)); }
  removeItem(k) { this.values.delete(k); }
}
beforeEach(() => { globalThis.localStorage = new Storage(); });
const account = "a".repeat(64), other = "b".repeat(64);
const policy = {
  code: "delivery", revision: 2, name: "خدمة", active: true, requiresLocations: true,
  requiredDocumentKinds: ["permit"], quoteTerms: "شروط خاصة", cancellationTerms: "إلغاء خاص",
};
const quote = {
  revision: 4, requestId: "7cd31e64-8e53-4c35-9994-53697020aa17",
  amountMinor: 12345, currency: "YER", scope: "وصف خاص", expiresAt: "2030-01-01T00:00:00Z",
};

test("checkpoints contain only scoped identifiers and a complete SHA-256 fingerprint", async () => {
  const p = await policyCheckpoint(policy), q = await quoteCheckpoint(55, quote);
  assert.equal(validServiceCheckpoint(p), true);
  assert.equal(validServiceCheckpoint(q), true);
  assert.deepEqual(Object.keys(p).sort(), ["code", "digest", "kind", "revision"]);
  assert.deepEqual(Object.keys(q).sort(), ["digest", "id", "kind", "requestId", "revision"]);
  assert.match(p.digest, /^[a-f0-9]{64}$/);
  assert.notEqual(p.digest, (await policyCheckpoint({...policy, quoteTerms: "آخر"})).digest);
  assert.notEqual(q.digest, (await quoteCheckpoint(55, {...quote, scope: "آخر"})).digest);
  assert.notEqual(q.digest, (await quoteCheckpoint(56, quote)).digest);
  assert.equal(q.digest, (await quoteCheckpoint(55, {...quote, expiresAt:"2029-12-31T21:00:00-03:00"})).digest);
  assert.equal(validServiceCheckpoint({...q, scope: quote.scope}), false);
  saveCheckpoint(account, p);
  saveCheckpoint(account, q);
  assert.equal(JSON.stringify([...localStorage.values]).includes("خاص"), false);
  assert.deepEqual(savedCheckpoints(account, "policy"), [p]);
  assert.deepEqual(savedCheckpoints(other, "quote"), []);
  assert.throws(() => checkpointKey("bad", p));
});

test("policy readback confirms only the exact next revision and preserves unresolved writes", async () => {
  const p = await policyCheckpoint(policy);
  assert.equal(await reconcilePolicy(p, policy), "retry");
  assert.equal(await reconcilePolicy(p, {...policy, revision: 3}), "confirmed");
  assert.equal(await reconcilePolicy(p, {...policy, revision: 3, active: false}), "superseded");
  assert.equal(await reconcilePolicy(p, {...policy, revision: 4}), "superseded");
  await assert.rejects(reconcilePolicy(p, undefined));
  const first = await policyCheckpoint({...policy, revision: 0});
  assert.equal(await reconcilePolicy(first, undefined), "retry");
});

test("quote readback never claims the private quote key or actor was confirmed", async () => {
  const q = await quoteCheckpoint(55, quote);
  const r = {id: 55, revision: 4, quote: null};
  assert.equal(await reconcileQuote(q, r), "retry");
  const current = {...r, revision: 5, quote: {...quote, revision: 5}};
  assert.equal(await reconcileQuote(q, current), "verify");
  assert.equal(await reconcileQuote(q, {...current, quote: {...current.quote, scope: "تغيير"}}), "superseded");
  assert.equal(await reconcileQuote(q, {...current, revision: 6, quote: null}), "superseded");
  await assert.rejects(reconcileQuote(q, {...r, id: 56}));
});

test("a different unresolved write cannot overwrite an existing checkpoint", async () => {
  const p = await policyCheckpoint(policy);
  const changed = await policyCheckpoint({...policy, name: "آخر"});
  saveCheckpoint(account, p);
  saveCheckpoint(account, p);
  assert.throws(() => saveCheckpoint(account, changed));
  saveCheckpoint(other, changed);
  removeCheckpoint(account, p);
  saveCheckpoint(account, changed);
  localStorage.setItem(checkpointKey(account, changed), '{"kind":"policy","private":"text"}');
  assert.throws(() => savedCheckpoints(account, "policy"));
});

test("checkpoint boundaries reject nil keys, unsafe revisions and misplaced records", async () => {
  const p = await policyCheckpoint(policy), q = await quoteCheckpoint(55, quote);
  assert.equal(validServiceCheckpoint({...q, requestId:"00000000-0000-0000-0000-000000000000"}), false);
  assert.equal(validServiceCheckpoint({...p, revision:Number.MAX_SAFE_INTEGER}), false);
  assert.equal(validServiceCheckpoint({...p, revision:Number.MAX_SAFE_INTEGER-1}), true);
  assert.equal(validServiceCheckpoint({...q, id:0}), false);
  assert.equal(validServiceCheckpoint({...q, revision:0}), false);
  const misplaced = checkpointKey(account, p) + "wrong";
  localStorage.setItem(misplaced, JSON.stringify(p));
  assert.throws(() => savedCheckpoints(account, "policy"));
});
