import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import test from "node:test";

registerHooks({
  resolve(specifier, context, next) {
    try {
      return next(specifier, context);
    } catch (error) {
      if (specifier.startsWith(".") && !/\.[a-z]+$/i.test(specifier))
        return next(specifier + ".ts", context);
      throw error;
    }
  },
});

const { ServiceError } = await import("@bthwani/api-client");
const { readStoreWorkspace } = await import("./read-store-workspace.ts");
const store = { id: 7 };
const session = { mode: "browser" };
const profile = { revision: "3" };
const orders = { items: [], more: false };

function fixture() {
  function read(value) {
    return async (requestedSession, requestedStore) => {
      assert.equal(requestedSession, session);
      assert.equal(requestedStore, store.id);
      return value;
    };
  }
  return {
    detail: read(store),
    profile: read(profile),
    storeAvailability: read({ revision: "2" }),
    listActiveServiceAreas: async () => [],
    items: read([]),
    storeOrderPage: async (requestedSession, requestedStore, filter) => {
      assert.equal(filter, "all");
      return read(orders)(requestedSession, requestedStore);
    },
    storeCaptains: read([]),
  };
}

test("a transient profile failure preserves the first order page and can be retried", async () => {
  const client = fixture();
  const failed = await readStoreWorkspace({
    ...client,
    profile: async () => { throw new ServiceError(503); },
  }, session, store.id);
  assert.equal(failed.profile, null);
  assert.equal(failed.orders, orders);
  assert.equal(failed.store, store);

  const recovered = await readStoreWorkspace(client, session, store.id);
  assert.equal(recovered.profile, profile);
  assert.equal(recovered.orders, orders);
});

test("denial at a protected section rejects mixed readbacks for the Store", async () => {
  for (const status of [401, 403, 404]) {
    const denial = new ServiceError(status);
    await assert.rejects(readStoreWorkspace({
      ...fixture(),
      storeCaptains: async () => { throw denial; },
    }, session, store.id), error => error === denial);
  }
});

test("a denied Store lookup does not start section reads", async () => {
  const denial = new ServiceError(404);
  let sectionReads = 0;
  await assert.rejects(readStoreWorkspace({
    ...fixture(),
    detail: async () => { throw denial; },
    profile: async () => { sectionReads++; },
  }, session, store.id), error => error === denial);
  assert.equal(sectionReads, 0);
});
