import assert from 'node:assert/strict';
import test from 'node:test';
import { registerHooks } from 'node:module';

registerHooks({
 resolve(specifier, context, next) {
  try { return next(specifier, context); }
  catch (error) {
   if (specifier.startsWith('.') && !/\.[a-z]+$/i.test(specifier)) return next(`${specifier}.ts`, context);
   throw error;
  }
 },
});

const { createClientContext } = await import('../../client-context.ts');
const { checkoutOperations } = await import('./checkout.ts');

test('native checkout readiness preserves the strict currency query', async () => {
 const originalRequest = globalThis.Request;
 const originalFetch = globalThis.fetch;
 let requested;
 // React Native's whatwg-fetch adds a timestamp for these cache modes.
 globalThis.Request = class extends originalRequest {
  constructor(input, options) {
   if (typeof input === 'string' && ['no-store', 'no-cache'].includes(options?.cache)) {
    const url = new URL(input);
    url.searchParams.set('_', '123');
    input = url.toString();
   }
   super(input, options);
  }
 };
 globalThis.fetch = async request => {
  requested = new URL(request.url);
  if ([...requested.searchParams.keys()].join(',') !== 'currency') return new Response('{}', { status: 400 });
  return new Response(JSON.stringify({ storeId: 2, currency: 'YER', state: 'wallet' }), {
   headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' },
  });
 };
 try {
  const context = createClientContext('http://127.0.0.1:60282', 'http://127.0.0.1:60281', 'native');
  const result = await checkoutOperations(context).checkoutPaymentReadiness(2, 'YER');
  assert.deepEqual(result, { storeId: 2, currency: 'YER', state: 'wallet' });
  assert.equal(requested.pathname, '/public/stores/2/checkout-payment-readiness');
  assert.equal(requested.search, '?currency=YER');
 } finally {
  globalThis.Request = originalRequest;
  globalThis.fetch = originalFetch;
 }
});
