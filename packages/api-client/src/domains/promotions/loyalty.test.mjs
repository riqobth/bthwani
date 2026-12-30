import test from 'node:test';
import assert from 'node:assert/strict';
import { registerHooks } from 'node:module';

registerHooks({
  resolve(specifier, context, nextResolve) {
    if ((specifier.startsWith('./') || specifier.startsWith('../')) && !/\.(ts|mjs|js)$/.test(specifier)) {
      return nextResolve(`${specifier}.ts`, context);
    }
    return nextResolve(specifier, context);
  },
});

const { loyaltyOperations } = await import('./loyalty.ts');

const reqId = '11111111-1111-4111-8111-111111111111';
const now = '2026-12-30T10:00:00Z';

const platformAccount = {
  id: 10,
  programScope: 'platform',
  storeId: null,
  personId: 7101,
  pointsBalance: 250,
  revision: 2,
  createdAt: now,
  updatedAt: now,
};

const storeAccount = {
  ...platformAccount,
  id: 11,
  programScope: 'store',
  storeId: 42,
};

const pool = {
  campaignKey: 'demo-seasonal-2026',
  fundingParty: 'platform',
  budgetLimitMinor: 100000,
  reservedMinor: 2500,
  currency: 'YER',
  revision: 2,
  createdAt: now,
  updatedAt: now,
};

const reserveResult = {
  pool,
  reservation: {
    id: 200,
    requestId: reqId,
    campaignKey: 'demo-seasonal-2026',
    orderId: 501,
    action: 'reserve',
    amountMinor: 2500,
    fundingParty: 'platform',
    createdAt: now,
  },
  replayed: false,
};

function fixture(data, status = 200) {
  const calls = [];
  const request = async (...args) => {
    calls.push(args);
    return { data, response: { ok: status >= 200 && status < 300, status } };
  };
  return {
    calls,
    ops: loyaltyOperations({
      api: { GET: request, POST: request },
      writeHeaders: () => ({}),
      bounded: (f) => f(undefined),
    }),
  };
}

test('reads an explicitly selected Operator loyalty account', async () => {
  const f = fixture(platformAccount);
  assert.deepEqual(await f.ops.readOperatorLoyaltyAccount({}, { programScope: 'platform', personId: 7101 }), platformAccount);
  assert.equal(f.calls[0][0], '/promotions/loyalty/operator-account');
  await assert.rejects(f.ops.readOperatorLoyaltyAccount({}, { programScope: 'platform', personId: 7102 }), { status: 503 });
  await assert.rejects(f.ops.readOperatorLoyaltyAccount({}, { programScope: 'platform', personId: 0 }), { status: 400 });
});

test('reads platform and store loyalty accounts with strict scope checks', async () => {
  const f = fixture(platformAccount);
  assert.deepEqual(await f.ops.readLoyaltyAccount({}, { programScope: 'platform', personId: 7101 }), platformAccount);
  assert.equal(f.calls[0][0], '/promotions/loyalty/account');
  assert.deepEqual(f.calls[0][1].params.query, { programScope: 'platform', personId: 7101 });

  assert.deepEqual(await f.ops.readLoyaltyAccount({}, { programScope: 'platform' }), platformAccount);
  assert.deepEqual(f.calls[1][1].params.query, { programScope: 'platform' });

  const fs = fixture(storeAccount);
  assert.deepEqual(await fs.ops.readLoyaltyAccount({}, { programScope: 'store', personId: 7101, storeId: 42 }), storeAccount);
  assert.deepEqual(fs.calls[0][1].params.query, { programScope: 'store', personId: 7101, storeId: 42 });

  await assert.rejects(
    fixture(platformAccount).ops.readLoyaltyAccount({}, { programScope: 'platform', personId: 7101, storeId: 42 }),
    { status: 400 },
  );
  await assert.rejects(
    fixture(storeAccount).ops.readLoyaltyAccount({}, { programScope: 'store', personId: 7101 }),
    { status: 400 },
  );
  await assert.rejects(
    fixture(platformAccount).ops.readLoyaltyAccount({}, { programScope: 'platform', personId: 0 }),
    { status: 400 },
  );
});

test('rejects malformed loyalty account responses', async () => {
  for (const patch of [
    { programScope: 'store', storeId: null },
    { storeId: 42 },
    { pointsBalance: -1 },
    { revision: 0 },
    { personId: 7102 },
    { updatedAt: 'not-a-date' },
  ]) {
    await assert.rejects(
      fixture({ ...platformAccount, ...patch }).ops.readLoyaltyAccount({}, { programScope: 'platform', personId: 7101 }),
      { status: 503 },
    );
  }
});

test('validates campaign budget reserve and release fencing', async () => {
  const input = {
    requestId: reqId,
    campaignKey: 'demo-seasonal-2026',
    orderId: 501,
    amountMinor: 2500,
    fundingParty: 'platform',
  };
  assert.deepEqual(await fixture(reserveResult, 201).ops.reserveCampaignBudget({}, input), reserveResult);

  await assert.rejects(
    fixture(reserveResult).ops.reserveCampaignBudget({}, { ...input, campaignKey: ' bad-key' }),
    { status: 400 },
  );
  await assert.rejects(
    fixture(reserveResult).ops.reserveCampaignBudget({}, { ...input, amountMinor: 0 }),
    { status: 400 },
  );
  await assert.rejects(
    fixture({ ...reserveResult, pool: { ...pool, reservedMinor: 100001 } }).ops.reserveCampaignBudget({}, input),
    { status: 503 },
  );
  await assert.rejects(fixture({}, 409).ops.reserveCampaignBudget({}, input), { status: 409 });

  const releaseRes = {
    pool: { ...pool, reservedMinor: 0, revision: 3 },
    reservation: { ...reserveResult.reservation, action: 'release' },
    replayed: false,
  };
  assert.deepEqual(await fixture(releaseRes).ops.releaseCampaignBudget({}, input), releaseRes);
  await assert.rejects(fixture(reserveResult).ops.releaseCampaignBudget({}, input), { status: 503 });
  await assert.rejects(
    fixture({ ...releaseRes, pool: { ...pool, fundingParty: 'store' } }).ops.releaseCampaignBudget({}, input),
    { status: 503 },
  );
});

test('lists only one person’s distinct loyalty scopes with descending cursors', async () => {
  const page = { accounts: [storeAccount, platformAccount], nextBeforeId: null };
  const f = fixture(page);
  assert.deepEqual(await f.ops.readMyLoyaltyAccounts({}, 12), page);
  assert.equal(f.calls[0][0], '/promotions/loyalty/my-accounts');
  assert.equal(f.calls[0][1].params.query.beforeId, 12);
  await assert.rejects(f.ops.readMyLoyaltyAccounts({}, 0), { status: 400 });
  for (const accounts of [
    [platformAccount, storeAccount],
    [storeAccount, { ...platformAccount, personId: 7102 }],
    [storeAccount, { ...storeAccount, id: 9 }],
    [{ ...storeAccount, pointsBalance: -1 }],
  ]) {
    await assert.rejects(fixture({ accounts, nextBeforeId: null }).ops.readMyLoyaltyAccounts({}), { status: 503 });
  }
  await assert.rejects(fixture({ ...page, nextBeforeId: 10 }).ops.readMyLoyaltyAccounts({}), { status: 503 });
  const accounts = Array.from({ length: 100 }, (_, i) => ({ ...storeAccount, id: 200 - i, storeId: 1000 + i }));
  const full = { accounts, nextBeforeId: 101 };
  assert.deepEqual(await fixture(full).ops.readMyLoyaltyAccounts({}, 201), full);
  await assert.rejects(fixture({ ...full, nextBeforeId: 102 }).ops.readMyLoyaltyAccounts({}), { status: 503 });
  await assert.rejects(fixture(null, 401).ops.readMyLoyaltyAccounts({}), { status: 401 });
});
