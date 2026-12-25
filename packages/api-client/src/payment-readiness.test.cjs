const { test } = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { productClient, ServiceError } = require(path.join(
  process.env.BTHWANI_CLIENT_TEST_OUTPUT, 'packages/api-client/src/index.js',
));

const originalFetch = global.fetch;
const failure = status => error => error instanceof ServiceError && error.status === status;
const client = () => productClient('http://127.0.0.1:1', 'http://127.0.0.1:1', 'browser');

test('public checkout readiness validates scope, state and private-field exclusion without caching', async () => {
  const api = client();
  let body = { storeId: 7, currency: 'YER', state: 'wallet' }, status = 200, calls = 0;
  try {
    global.fetch = async request => {
      calls++;
      const url = new URL(request.url);
      assert.equal(url.pathname, '/public/stores/7/checkout-payment-readiness');
      assert.deepEqual([...url.searchParams], [['currency', 'YER']]);
      assert.equal(request.method, 'GET');
      assert.equal(request.cache, 'no-store');
      return Response.json(body, { status });
    };
    for (const state of ['wallet', 'cash', 'agreement_gap']) {
      body = { storeId: 7, currency: 'YER', state };
      assert.deepEqual(await api.checkoutPaymentReadiness(7, 'YER'), body);
    }
    for (body of [
      null, { storeId: 8, currency: 'YER', state: 'wallet' },
      { storeId: 7, currency: 'USD', state: 'wallet' },
      { storeId: 7, currency: 'YER', state: 'unknown' },
      { storeId: 7, currency: 'YER', state: 'cash', versionId: 'private' },
    ]) await assert.rejects(api.checkoutPaymentReadiness(7, 'YER'), failure(503));
    for (status of [404, 503]) await assert.rejects(api.checkoutPaymentReadiness(7, 'YER'), failure(status));
    const before = calls;
    await assert.rejects(api.checkoutPaymentReadiness(0, 'YER'), failure(400));
    await assert.rejects(api.checkoutPaymentReadiness(7, 'yer'), failure(400));
    assert.equal(calls, before);
  } finally { global.fetch = originalFetch; }
});

test('merchant readiness is scoped, private, ordered and fails closed on denied reads', async () => {
  const api = client(), session = { mode: 'browser' };
  let body = { storeId: 7, gapCurrencies: ['SAR', 'USD'] }, status = 200, calls = 0;
  try {
    global.fetch = async request => {
      calls++;
      assert.equal(new URL(request.url).pathname, '/stores/7/agreement-readiness');
      assert.equal(request.method, 'GET');
      assert.equal(request.cache, 'no-store');
      return Response.json(body, { status });
    };
    assert.deepEqual(await api.merchantStoreAgreementReadiness(session, 7), body);
    body = { storeId: 7, gapCurrencies: [] };
    assert.deepEqual(await api.merchantStoreAgreementReadiness(session, 7), body);
    // The wire syntax admits all 26^3 uppercase codes. The maximum is valid.
    const codes = [];
    for (let a = 65; a <= 90; a++) for (let b = 65; b <= 90; b++)
      for (let c = 65; c <= 90; c++) codes.push(String.fromCharCode(a, b, c));
    body = { storeId: 7, gapCurrencies: codes };
    assert.equal((await api.merchantStoreAgreementReadiness(session, 7)).gapCurrencies.length, 17576);
    for (body of [
      null, { storeId: 8, gapCurrencies: [] }, { storeId: 7 },
      { storeId: 7, gapCurrencies: null }, { storeId: 7, gapCurrencies: ['usd'] },
      { storeId: 7, gapCurrencies: ['USD', 'USD'] }, { storeId: 7, gapCurrencies: ['USD', 'SAR'] },
      { storeId: 7, gapCurrencies: [], commissionBps: 500 },
    ]) await assert.rejects(api.merchantStoreAgreementReadiness(session, 7), failure(503));
    for (status of [401, 403, 404, 503]) {
      await assert.rejects(api.merchantStoreAgreementReadiness(session, 7), failure(status));
    }
    const before = calls;
    await assert.rejects(api.merchantStoreAgreementReadiness(session, 0), failure(400));
    assert.equal(calls, before);
  } finally { global.fetch = originalFetch; }
});
