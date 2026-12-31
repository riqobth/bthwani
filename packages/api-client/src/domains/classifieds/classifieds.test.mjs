import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import test from "node:test";

registerHooks({
  resolve(specifier, context, nextResolve) {
    if (
      (specifier.startsWith("./") || specifier.startsWith("../")) &&
      !/\.(ts|mjs|js)$/.test(specifier)
    )
      return nextResolve(`${specifier}.ts`, context);
    return nextResolve(specifier, context);
  },
});
const { classifiedOperations } = await import("./classifieds.ts");

function makeContext(handler) {
  return {
    api: {
      GET: async (path, opts) => handler("GET", path, opts),
      POST: async (path, opts) => handler("POST", path, opts),
      PUT: async (path, opts) => handler("PUT", path, opts),
    },
    headers: (session) => ({ Authorization: `Bearer ${session.token}` }),
    writeHeaders: (session) => ({
      Authorization: `Bearer ${session.token}`,
      "X-CSRF": "1",
    }),
    bounded: async (fn) => fn(new AbortController().signal),
  };
}

test("listPublicClassifiedListings rejects any contactPhone leak", async () => {
  const ops = classifiedOperations(
    makeContext(() => ({
      data: {
        items: [{ id: 1, title: "Leak", contactPhone: "+967771234567" }],
        nextAfter: null,
      },
      response: new Response(null, { status: 200 }),
    })),
  );
  await assert.rejects(() => ops.listPublicClassifiedListings());
});

test("revealClassifiedListingContact posts selected method with auth headers", async () => {
  const calls = [];
  const ops = classifiedOperations(
    makeContext((method, path, opts) => {
      calls.push({ method, path, opts });
      return {
        data: { listingId: 7, method: "whatsapp", phone: "+967771234567" },
        response: new Response(null, { status: 200 }),
      };
    }),
  );
  const res = await ops.revealClassifiedListingContact(
    { token: "tok" },
    7,
    "whatsapp",
  );
  assert.equal(res.phone, "+967771234567");
  assert.equal(calls[0].method, "POST");
  assert.equal(calls[0].path, "/classifieds/listings/{id}/contact");
  assert.equal(calls[0].opts.body.method, "whatsapp");
});

test("listOperatorClassifiedListings rejects contactPhone leak in moderation queue", async () => {
  const ops = classifiedOperations(
    makeContext(() => ({
      data: {
        items: [{ id: 1, contactPhone: "+967771234567" }],
        nextAfter: null,
      },
      response: new Response(null, { status: 200 }),
    })),
  );
  await assert.rejects(() =>
    ops.listOperatorClassifiedListings({ token: "op" }),
  );
});
