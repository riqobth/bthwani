import test from 'node:test';
import assert from 'node:assert/strict';
import { registerHooks } from 'node:module';

registerHooks({
  resolve(specifier, context, nextResolve) {
    if ((specifier.startsWith('./') || specifier.startsWith('../')) && !/\.(ts|mjs|js)$/.test(specifier)) {
      return nextResolve(specifier + '.ts', context);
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

const earnResult = {
  account: platformAccount,
  entry: {
    id: 100,
    requestId: reqId,
    accountId: 10,
    entryKind: 'earn',
    pointsDelta: 50,
    fundingParty: 'platform',
    orderId: null,
    createdAt: now,
  },
  replayed: false,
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

test('validates earn, redeem, and reverse loyalty mutations', async () => {
  const earnInput = {
    requestId: reqId,
    programScope: 'platform',
    personId: 7101,
    points: 50,
    fundingParty: 'platform',
  };
  assert.deepEqual(await fixture(earnResult, 201).ops.earnLoyaltyPoints({}, earnInput), earnResult);
  assert.deepEqual(
    await fixture({ ...earnResult, replayed: true }, 200).ops.earnLoyaltyPoints({}, earnInput),
    { ...earnResult, replayed: true },
  );
  await assert.rejects(fixture(earnResult).ops.earnLoyaltyPoints({}, { ...earnInput, points: 0 }), { status: 400 });
  await assert.rejects(fixture(earnResult).ops.earnLoyaltyPoints({}, { ...earnInput, points: 1.5 }), { status: 400 });
  await assert.rejects(fixture(earnResult).ops.earnLoyaltyPoints({}, { ...earnInput, fundingParty: 'unknown' }), { status: 400 });
  await assert.rejects(
    fixture({ ...earnResult, entry: { ...earnResult.entry, pointsDelta: 25 } }).ops.earnLoyaltyPoints({}, earnInput),
    { status: 503 },
  );

  const redeemRes = {
    account: { ...platformAccount, pointsBalance: 200, revision: 3 },
    entry: { ...earnResult.entry, entryKind: 'redeem', pointsDelta: -50 },
    replayed: false,
  };
  assert.deepEqual(await fixture(redeemRes).ops.redeemLoyaltyPoints({}, earnInput), redeemRes);
  await assert.rejects(fixture({}, 409).ops.redeemLoyaltyPoints({}, earnInput), { status: 409 });
  await assert.rejects(
    fixture({ ...redeemRes, entry: { ...redeemRes.entry, pointsDelta: 50 } }).ops.redeemLoyaltyPoints({}, earnInput),
    { status: 503 },
  );

  const reverseInput = {
    requestId: reqId,
    programScope: 'platform',
    personId: 7101,
    pointsDelta: -30,
    fundingParty: 'shared',
    orderId: 501,
  };
  const reverseRes = {
    account: { ...platformAccount, pointsBalance: 220, revision: 3 },
    entry: { ...earnResult.entry, entryKind: 'reverse', pointsDelta: -30, fundingParty: 'shared', orderId: 501 },
    replayed: false,
  };
  assert.deepEqual(await fixture(reverseRes).ops.reverseLoyaltyPoints({}, reverseInput), reverseRes);
  await assert.rejects(
    fixture(reverseRes).ops.reverseLoyaltyPoints({}, { ...reverseInput, pointsDelta: 0 }),
    { status: 400 },
  );
  await assert.rejects(
    fixture({ ...reverseRes, entry: { ...reverseRes.entry, pointsDelta: 30 } }).ops.reverseLoyaltyPoints({}, reverseInput),
    { status: 503 },
  );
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
