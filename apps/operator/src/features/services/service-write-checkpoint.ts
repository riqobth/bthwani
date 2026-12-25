import type { QuoteServiceRequestInput, SaveServicePolicyInput, ServicePolicy, ServiceRequest } from "@bthwani/api-client";

export type PolicyCheckpoint = {
  kind: "policy";
  code: string;
  revision: number;
  digest: string;
};
export type QuoteCheckpoint = {
  kind: "quote";
  id: number;
  revision: number;
  requestId: string;
  digest: string;
};
export type ServiceCheckpoint = PolicyCheckpoint | QuoteCheckpoint;
export type CheckpointResult = "confirmed" | "retry" | "verify" | "superseded";
const digestPattern = /^[a-f0-9]{64}$/;
const uuidPattern = /^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/;
const codePattern = /^[a-z][a-z0-9_]{1,47}$/;
const integer = (v: unknown, min: number): v is number =>
  typeof v === "number" && Number.isSafeInteger(v) && v >= min && v < Number.MAX_SAFE_INTEGER;

export function validServiceCheckpoint(value: unknown): value is ServiceCheckpoint {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  const c = value as Record<string, unknown>;
  if (typeof c.digest !== "string" || !digestPattern.test(c.digest)) return false;
  if (c.kind === "policy")
    return Object.keys(c).length === 4 && typeof c.code === "string" &&
      codePattern.test(c.code) && integer(c.revision, 0);
  return c.kind === "quote" && Object.keys(c).length === 5 &&
    integer(c.id, 1) && integer(c.revision, 1) && typeof c.requestId === "string" &&
    uuidPattern.test(c.requestId) && c.requestId !== "00000000-0000-0000-0000-000000000000";
}

function policyFields(p: SaveServicePolicyInput) {
  return [p.code, p.revision, p.name, p.active, p.requiresLocations,
    p.requiredDocumentKinds, p.quoteTerms, p.cancellationTerms];
}
function quoteFields(id: number, q: QuoteServiceRequestInput) {
  return [id, q.revision, q.requestId, q.amountMinor, q.currency, q.scope, Date.parse(q.expiresAt)];
}
async function digest(fields: unknown[]): Promise<string> {
  if (!globalThis.crypto?.subtle) throw new Error("Secure fingerprint unavailable");
  const bytes = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(JSON.stringify(fields)));
  return Array.from(new Uint8Array(bytes), x => x.toString(16).padStart(2, "0")).join("");
}
export async function policyCheckpoint(input: SaveServicePolicyInput): Promise<PolicyCheckpoint> {
  return {kind: "policy", code: input.code, revision: input.revision, digest: await digest(policyFields(input))};
}
export async function quoteCheckpoint(id: number, input: QuoteServiceRequestInput): Promise<QuoteCheckpoint> {
  return {kind: "quote", id, revision: input.revision, requestId: input.requestId,
    digest: await digest(quoteFields(id, input))};
}
export async function reconcilePolicy(c: PolicyCheckpoint, policy?: ServicePolicy): Promise<CheckpointResult> {
  if (!policy) {
    if (c.revision === 0) return "retry";
    throw new Error("Policy history unavailable");
  }
  if (policy.code !== c.code || policy.revision < c.revision) throw new Error("Invalid policy readback");
  if (policy.revision === c.revision) return "retry";
  if (policy.revision === c.revision + 1 &&
    await digest(policyFields({...policy, revision: c.revision})) === c.digest) return "confirmed";
  return "superseded";
}
export async function reconcileQuote(c: QuoteCheckpoint, request: ServiceRequest): Promise<CheckpointResult> {
  if (request.id !== c.id || request.revision < c.revision) throw new Error("Invalid request readback");
  if (request.revision === c.revision) return "retry";
  const q = request.quote;
  if (q && q.revision === c.revision + 1 &&
    await digest(quoteFields(c.id, {...q, revision: c.revision, requestId: c.requestId})) === c.digest)
    // Readback does not expose the quote key or author. Require explicit review.
    return "verify";
  return "superseded";
}

export function checkpointPrefix(scope: string, kind: ServiceCheckpoint["kind"]) {
  if (!digestPattern.test(scope)) throw new Error("Invalid account scope");
  return "bthwani.service-write.v1." + scope + "." + kind + ".";
}
export function checkpointKey(scope: string, c: ServiceCheckpoint) {
  if (!validServiceCheckpoint(c)) throw new Error("Invalid checkpoint");
  return checkpointPrefix(scope, c.kind) + (c.kind === "quote" ? c.requestId : c.digest);
}
export function savedCheckpoints(scope: string, kind: ServiceCheckpoint["kind"]): ServiceCheckpoint[] {
  const prefix = checkpointPrefix(scope, kind);
  const out: ServiceCheckpoint[] = [];
  for (let i = 0; i < localStorage.length; i++) {
    const key = localStorage.key(i);
    if (!key?.startsWith(prefix)) continue;
    const value: unknown = JSON.parse(localStorage.getItem(key) ?? "null");
    if (!validServiceCheckpoint(value) || value.kind !== kind || checkpointKey(scope, value) !== key)
      throw new Error("Invalid saved checkpoint");
    out.push(value);
  }
  return out;
}
export function saveCheckpoint(scope: string, c: ServiceCheckpoint) {
  const key = checkpointKey(scope, c);
  const existing = savedCheckpoints(scope, c.kind);
  if (existing.some(item => checkpointKey(scope, item) !== key)) throw new Error("Another write needs recovery");
  const raw = JSON.stringify(c);
  const previous = localStorage.getItem(key);
  if (previous !== null && previous !== raw) throw new Error("Checkpoint intent changed");
  localStorage.setItem(key, raw);
  if (localStorage.getItem(key) !== raw) throw new Error("Checkpoint unavailable");
}
export function removeCheckpoint(scope: string, c: ServiceCheckpoint) {
  localStorage.removeItem(checkpointKey(scope, c));
}
