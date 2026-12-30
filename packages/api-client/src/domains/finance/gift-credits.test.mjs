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

const { giftCreditOperations } = await import('./gift-credits.ts');

const reqKey = '11111111-1111-4111-8111-111111111111';
const verifyKey = '22222222-2222-4222-8222-222222222222';
const redeemKey = '33333333-3333-4333-8333-333333333333';
const cancelKey = '44444444-4444-4444-8444-444444444444';

const baseCredit = {
  id: 12,
  requestId: reqKey,
  payerPersonId: 7101,
  recipientPersonId: null,
  recipientVerified: false,
  invitationClaimed: false,
  amountMinor: 50000,
  remainingMinor: 50000,
  discountMinor: 0,
  currency: 'YER',
  noAutoExpiry: true,
  eligibleStoreIds: [1],
  payerDebited: false,
  state: 'pending_recipient_verification',
  revision: 1,
  createdAt: '2026-12-30T10:00:00Z',
  updatedAt: '2026-12-30T10:00:00Z',
};

const activeCredit = {
  ...baseCredit,
  recipientPersonId: 7103,
  recipientVerified: true,
  payerDebited: true,
  state: 'active',
  revision: 2,
};

function fixture(data, status = 200) {
  const calls = [];
  const request = async (...args) => {
    calls.push(args);
    return { data, response: { ok: status >= 200 && status < 300, status } };
  };
  return {
    calls,
    ops: giftCreditOperations({
      api: { GET: request, POST: request },
      writeHeaders: () => ({}),
      bounded: (fn) => fn(undefined),
    }),
  };
}

test('issues and claims invitation tokens without accepting malformed responses or inputs', async () => {
  const token = 'a'.repeat(43);
  const issued = fixture({ token });
  assert.equal(await issued.ops.issueGiftCreditInvitation({}, 12, reqKey), token);
  assert.equal(issued.calls[0][0], '/finance/gift-credits/{id}/invitation');
  assert.deepEqual(issued.calls[0][1].body, { requestId: reqKey });
  assert.equal(await fixture({ token: null }).ops.issueGiftCreditInvitation({}, 12, reqKey), null);
  await assert.rejects(fixture({ token: 'short' }).ops.issueGiftCreditInvitation({}, 12, reqKey));
  await assert.rejects(issued.ops.issueGiftCreditInvitation({}, 0, reqKey), { status: 400 });
  const claimed = fixture({ giftId: 12 });
  assert.equal(await claimed.ops.claimGiftCreditInvitation({}, token), 12);
  assert.equal(claimed.calls[0][0], '/finance/gift-credit-invitations/claim');
  assert.deepEqual(claimed.calls[0][1].body, { token });
  await assert.rejects(claimed.ops.claimGiftCreditInvitation({}, 'short'), { status: 400 });
  await assert.rejects(fixture({ giftId: 0 }).ops.claimGiftCreditInvitation({}, token));
  await assert.rejects(fixture({}, 429).ops.claimGiftCreditInvitation({}, token), { status: 429 });
});

test('issues an unfunded gift even with a preselected recipient and reuses request IDs', async () => {
  const f = fixture(baseCredit, 201);
  const input = {
    requestId: reqKey,
    amountMinor: 50000,
    discountMinor: 0,
    currency: 'YER',
    eligibleStoreIds: [1],
  };
  const first = await f.ops.issueGiftCredit({}, input);
  const replay = await f.ops.issueGiftCredit({}, input);
  assert.deepEqual(first, baseCredit);
  assert.deepEqual(replay, baseCredit);
  assert.equal(f.calls[0][0], '/finance/gift-credits');
  assert.equal(f.calls[0][1].body.requestId, reqKey);
  assert.equal(f.calls[1][1].body.requestId, reqKey);

  const preselectedCredit = { ...baseCredit, recipientPersonId: 7103 };
  const preselected = fixture(preselectedCredit, 201);
  assert.deepEqual(
    await preselected.ops.issueGiftCredit({}, {
      ...input,
      recipientPersonId: 7103,
    }),
    preselectedCredit,
  );
  assert.deepEqual(preselected.calls[0][1].body, { ...input, recipientPersonId: 7103 });
});

test('rejects discountMinor > 0 and invalid issue inputs', async () => {
  const valid = { requestId: reqKey, amountMinor: 1000, currency: 'YER' };
  for (const patch of [
    { discountMinor: 1 },
    { discountMinor: 500 },
    { discountMinor: -1 },
    { amountMinor: 0 },
    { amountMinor: -10 },
    { amountMinor: 1.5 },
    { requestId: '00000000-0000-0000-0000-000000000000' },
    { requestId: '11111111-1111-4111-8111-ABCDEFABCDEF' },
    { currency: 'yer' },
    { eligibleStoreIds: [] },
    { eligibleStoreIds: [0] },
    { recipientPersonId: 0 },
  ]) {
    await assert.rejects(fixture(baseCredit, 201).ops.issueGiftCredit({}, { ...valid, ...patch }), {
      status: 400,
    });
  }
});

test('reads gift credit with events and rejects invalid IDs', async () => {
  const withEvents = {
    ...baseCredit,
    events: [
      {
        id: 1,
        requestId: reqKey,
        eventKind: 'issued_pending',
        actorPersonId: 7101,
        amountMinor: 50000,
        remainingAfterMinor: 50000,
        storeId: null,
        orderId: null,
        reason: null,
        createdAt: '2026-12-30T10:00:00Z',
      },
    ],
  };
  const f = fixture(withEvents);
  assert.deepEqual(await f.ops.readGiftCredit({}, 12), withEvents);
  assert.equal(f.calls[0][0], '/finance/gift-credits/{id}');

  for (const badId of [0, -5, 1.2, Number.NaN]) {
    await assert.rejects(fixture(withEvents).ops.readGiftCredit({}, badId), { status: 400 });
  }
});

test('verifies recipient, redeems partially, and cancels unused or partially-used', async () => {
  const vf = fixture(activeCredit);
  assert.deepEqual(
    await vf.ops.verifyGiftCreditRecipient({}, 12, {
      requestId: verifyKey,
      recipientPersonId: 7103,
    }),
    activeCredit,
  );
  await assert.rejects(
    fixture(baseCredit).ops.verifyGiftCreditRecipient({}, 12, {
      requestId: verifyKey,
      recipientPersonId: 7103,
    }),
    { status: 503 },
  );

  const partial = { ...activeCredit, remainingMinor: 20000, state: 'partially_redeemed', revision: 3 };
  const rf = fixture(partial);
  assert.deepEqual(
    await rf.ops.redeemGiftCredit({}, 12, {
      requestId: redeemKey,
      amountMinor: 30000,
      storeId: 1,
      orderId: 55,
    }),
    partial,
  );
  await assert.rejects(
    rf.ops.redeemGiftCredit({}, 12, { requestId: redeemKey, amountMinor: 0 }),
    { status: 400 },
  );
  await assert.rejects(
    rf.ops.redeemGiftCredit({}, 12, { requestId: redeemKey, amountMinor: 100, storeId: 0 }),
    { status: 400 },
  );

  const cancelled = { ...activeCredit, remainingMinor: 0, payerDebited: false, state: 'cancelled', revision: 3 };
  assert.deepEqual(
    await fixture(cancelled).ops.cancelGiftCredit({}, 12, {
      requestId: cancelKey,
      reason: 'إلغاء قبل الاستخدام',
    }),
    cancelled,
  );

  const review = { ...partial, state: 'exceptional_review', revision: 4 };
  assert.deepEqual(
    await fixture(review).ops.cancelGiftCredit({}, 12, {
      requestId: cancelKey,
      reason: 'مراجعة المتبقي',
    }),
    review,
  );

  await assert.rejects(
    fixture(activeCredit).ops.cancelGiftCredit({}, 12, { requestId: cancelKey }),
    { status: 503 },
  );
  await assert.rejects(
    fixture(cancelled).ops.cancelGiftCredit({}, 12, { requestId: cancelKey, reason: 'bad\u0000text' }),
    { status: 400 },
  );
  await assert.rejects(
    fixture({}, 403).ops.cancelGiftCredit({}, 12, { requestId: cancelKey }),
    { status: 403 },
  );
});

test('rejects malformed gift credit responses', async () => {
  for (const patch of [
    { id: 99 },
    { discountMinor: 100 },
    { noAutoExpiry: false },
    { remainingMinor: 60000 },
    { currency: 'yer' },
    { state: 'expired' },
    { revision: 0 },
    { eligibleStoreIds: [] },
    { events: [{ id: 0 }] },
  ]) {
    await assert.rejects(fixture({ ...baseCredit, ...patch }).ops.readGiftCredit({}, 12), {
      status: 503,
    });
  }
});

test('only command responses carry the server-certified fence', async () => {
  const ops = giftCreditOperations({
    api: {
      POST: async () => ({ response: new Response(null, {
        status: 409, headers: { 'X-Gift-Request-Fenced': 'true' },
      }) }),
      GET: async () => ({ response: new Response(null, {
        status: 409, headers: { 'X-Gift-Request-Fenced': 'true' },
      }) }),
    },
    writeHeaders: () => ({}),
    bounded: (fn) => fn(undefined),
  });
  await assert.rejects(
    ops.issueGiftCredit({}, { requestId: reqKey, amountMinor: 50000, currency: 'YER' }),
    (error) => error.status === 409 && error.giftRequestFenced === true,
  );
  await assert.rejects(ops.readGiftCredit({}, 12),
    (error) => error.status === 409 && error.giftRequestFenced === false);
});

test('gift pages reject duplicate, out-of-order and mismatched cursors', async () => {
  const page = { credits: [baseCredit], nextBeforeId: null };
  const calls = [];
  const ops = giftCreditOperations({
    api: { GET: async (path, options) => {
      calls.push({path, options});
      return { response: {ok: true}, data: page };
    }},
    writeHeaders: () => ({}),
    bounded: fn => fn(undefined),
  });
  assert.deepEqual(await ops.readMyGiftCredits({}), page);
  assert.equal(calls[0].path, '/finance/gift-credits');
  page.credits = [baseCredit, baseCredit];
  await assert.rejects(ops.readMyGiftCredits({}), {status: 503});
  page.credits = [baseCredit];
  await assert.rejects(ops.readMyGiftCredits({}, baseCredit.id), {status: 503});
  page.nextBeforeId = baseCredit.id;
  await assert.rejects(ops.readMyGiftCredits({}), {status: 503});
  await assert.rejects(ops.readMyGiftCredits({}, 0), {status: 400});
});
