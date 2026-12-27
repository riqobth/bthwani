const { test } = require('node:test');
const assert = require('node:assert/strict');
const source = process.env.BTHWANI_CLIENT_TEST_OUTPUT
  ? require('node:path').join(process.env.BTHWANI_CLIENT_TEST_OUTPUT, 'apps/operator/src/features/feasibility/feasibility.js')
  : './feasibility.ts';
const {
  estimateDelivery, deliveryBreakEven, estimateWheel, drawWheel, createListing, changeListing,
  startDeliveryPlan, useDeliveryPlan, cancelDeliveryPlan, renewDeliveryPlan,
  createBudget, reserveBudget, markUnknown, settleBudget, stopBudget, estimateIntelligencePlan,
} = require(source);

test('delivery comparison finds the first covered order count or reports no break-even', () => {
  assert.equal(deliveryBreakEven(1200, 400, 4), 3);
  assert.equal(deliveryBreakEven(1201, 400, 4), 4);
  assert.equal(deliveryBreakEven(1601, 400, 4), null);
  assert.equal(deliveryBreakEven(0, 0, 1), 0);
  assert.equal(deliveryBreakEven(1, 0, 1), null);
  assert.throws(()=>deliveryBreakEven(1, 1, 0));
});

test('delivery estimates cap covered orders and distinguish customer savings from platform margin', () => {
  assert.deepEqual(estimateDelivery({ price: 1200, fee: 400, cost: 250, included: 4, used: 6 }),
    { covered: 4, savings: 400, margin: 200, maximumCost: 1000 });
  assert.equal(estimateDelivery({ price: 0, fee: 400, cost: 250, included: 4, used: 0 }).margin, 0);
  assert.throws(() => estimateDelivery({ price: -1, fee: 1, cost: 1, included: 1, used: 1 }));
});

test('delivery plan requires consent and preserves its terms, usage and expiry', () => {
  const plan = { price: 1200, fee: 400, cost: 250, included: 2 };
  assert.throws(() => startDeliveryPlan(plan, false, 0));
  let subscription = startDeliveryPlan(plan, true, 0);
  assert.equal(subscription.state, 'active');
  assert.deepEqual(subscription.plan, plan);
  plan.included = 10;
  assert.equal(subscription.plan.included, 2);
  assert.throws(() => useDeliveryPlan(subscription, 'a', 0, false));
  subscription = useDeliveryPlan(subscription, 'a', 1, true);
  assert.deepEqual(useDeliveryPlan(subscription, 'a', 1, true), subscription);
  subscription = cancelDeliveryPlan(subscription, 2);
  subscription = useDeliveryPlan(subscription, 'b', 29, true);
  assert.throws(() => useDeliveryPlan(subscription, 'c', 29, true));
  assert.throws(() => useDeliveryPlan(subscription, 'c', 30, true));
  assert.equal(subscription.state, 'cancel_scheduled');
});

test('delivery expiry denies a new order even when coverage remains', () => {
  const subscription = startDeliveryPlan({ price: 1, fee: 1, cost: 1, included: 2 }, true, 5);
  assert.throws(() => useDeliveryPlan(subscription, 'a', 4, true));
  assert.equal(useDeliveryPlan(subscription, 'a', 34, true).orders.length, 1);
  assert.throws(() => useDeliveryPlan(subscription, 'a', 35, true));
  assert.throws(() => cancelDeliveryPlan(subscription, 35));
});

test('delivery study freezes store scope, minimum and duration and requires separate renewal consent', () => {
  const plan = { price: 900, fee: 100, cost: 75, included: 3, durationDays: 90,
    minimumSubtotal: 200, storeIds: ['restaurant-1'] };
  let subscription = startDeliveryPlan(plan, true, 5, true);
  plan.storeIds.push('restaurant-2');
  assert.equal(subscription.endsDay, 95);
  assert.throws(() => useDeliveryPlan(subscription, 'a', 6, true, { storeId: 'restaurant-2', subtotal: 200 }));
  assert.throws(() => useDeliveryPlan(subscription, 'a', 6, true, { storeId: 'restaurant-1', subtotal: 199 }));
  subscription = useDeliveryPlan(subscription, 'a', 6, true, { storeId: 'restaurant-1', subtotal: 200 });
  assert.equal(subscription.orders.length, 1);
  assert.throws(() => renewDeliveryPlan(subscription, 94, true));
  assert.throws(() => renewDeliveryPlan(subscription, 95, false));
  const renewed = renewDeliveryPlan(subscription, 95, true);
  assert.equal(renewed.endsDay, 185);
  assert.equal(renewed.renewalConsent, true);
  assert.equal(renewDeliveryPlan(renewed, 185, true).endsDay, 275);
  assert.deepEqual(renewed.orders, []);
  assert.throws(() => renewDeliveryPlan(cancelDeliveryPlan(subscription, 7), 95, true));
  assert.throws(() => renewDeliveryPlan(startDeliveryPlan(plan, true, 5), 95, true));
});

test('delivery study rejects invalid scope and terms', () => {
  const plan = { price: 1, fee: 1, cost: 1, included: 1 };
  for (const patch of [{ durationDays: 0 }, { durationDays: 366 }, { minimumSubtotal: -1 },
    { storeIds: [] }, { storeIds: ['a', 'a'] }, { storeIds: ['bad id'] }]) {
    assert.throws(() => startDeliveryPlan({ ...plan, ...patch }, true, 0));
  }
});

test('delivery study includes zero values and the first day and rejects dates beyond its bound', () => {
  const plan = { price: 0, fee: 0, cost: 0, included: 1, durationDays: 1,
    minimumSubtotal: 0, storeIds: ['a'] };
  const first = startDeliveryPlan(plan, true, 0, true);
  assert.equal(useDeliveryPlan(first, 'order', 0, true, { storeId: 'a', subtotal: 0 }).orders.length, 1);
  assert.equal(cancelDeliveryPlan(first, 0).state, 'cancel_scheduled');
  const later = startDeliveryPlan(plan, true, 5);
  assert.throws(() => cancelDeliveryPlan(later, 4));
  assert.throws(() => useDeliveryPlan(later, 'order', 4, true, { storeId: 'a', subtotal: 0 }));
  assert.equal(startDeliveryPlan(plan, true, 36499).endsDay, 36500);
  assert.throws(() => startDeliveryPlan(plan, true, 36500));
});

test('wheel enforces one spin per participant and reserves the largest prize before drawing', () => {
  const initial = { spent: 0, draws: [] };
  const first = drawWheel(initial, 'customer-1', 9999, 500);
  assert.equal(first.draws[0].prize, 300);
  assert.equal(first.spent, 300);
  assert.throws(() => drawWheel(first, 'customer-1', 0, 500));
  assert.throws(() => drawWheel(first, 'customer-2', 0, 500));
  assert.deepEqual(initial, { spent: 0, draws: [] });
  assert.throws(() => drawWheel(initial, 'customer-2', 10000, 500));
});

test('wheel estimate agrees with all possible draws and bounds exposure', () => {
  let sum = 0;
  for (let roll = 0; roll < 10000; roll++) {
    const state = drawWheel({ spent: 0, draws: [] }, 'a', roll, 300);
    sum += state.spent;
  }
  assert.deepEqual(estimateWheel(100), { expected: 4000, maximum: 30000 });
  assert.equal(estimateWheel(1).expected, sum / 10000);
  assert.throws(() => estimateWheel(-1));
});

test('listing needs review and expires before further inquiries', () => {
  const draft = createListing({ title: 'دراجة للبيع', category: 'goods', city: 'الرياض' }, 7);
  assert.throws(() => changeListing(draft, 'approve', 0));
  const pending = changeListing(draft, 'submit', 0);
  assert.throws(() => changeListing(pending, 'inquire', 0));
  const published = changeListing(pending, 'approve', 0);
  assert.equal(changeListing(published, 'inquire', 1).inquiries, 1);
  assert.throws(() => changeListing(published, 'inquire', 7));
  assert.equal(changeListing(published, 'expire', 7).state, 'expired');
  assert.throws(() => changeListing(draft, 'reject', 0));
  assert.throws(() => changeListing(draft, 'inquire', 0));
  assert.throws(() => changeListing(pending, 'expire', 7));
  assert.throws(() => changeListing(published, 'reject', 0));
  assert.throws(() => changeListing(published, 'submit', 0));
  assert.throws(() => createListing({ title: '', category: 'goods', city: '' }, 7));
});

test('listing accepts each proposed category and enforces text and duration boundaries', () => {
  for (const category of ['goods', 'vehicles', 'property', 'services']) {
    assert.equal(createListing({ title: '12345', category, city: '12' }, 365).category, category);
  }
  const input = { title: '12345', category: 'goods', city: '12' };
  for (const patch of [{ title: '1234' }, { title: 'x'.repeat(101) }, { city: '1' },
    { city: 'x'.repeat(61) }, { category: 'pending' }]) {
    assert.throws(() => createListing({ ...input, ...patch }, 7));
  }
  assert.throws(() => createListing(input, 0));
  assert.throws(() => createListing(input, 366));
  const pending = changeListing(createListing(input, 7), 'submit', 0);
  const rejected = changeListing(pending, 'reject', 0);
  assert.equal(rejected.state, 'rejected');
  assert.equal(changeListing(rejected, 'submit', 1).state, 'pending');
  assert.throws(() => changeListing(pending, 'approve', 7));
});

test('participant and request identifiers reject malformed input', () => {
  for (const id of ['', 'a b', '<script>', 'x'.repeat(65)]) {
    assert.throws(() => drawWheel({ spent: 0, draws: [] }, id, 0, 300));
    assert.throws(() => reserveBudget(createBudget(10), id, 1));
  }
});

test('AI budget reserves once, holds unknown usage, reconciles and stops new requests', () => {
  let budget = createBudget(100);
  budget = reserveBudget(budget, 'request-1', 70);
  assert.deepEqual(reserveBudget(budget, 'request-1', 70), budget);
  assert.throws(() => reserveBudget(budget, 'request-1', 60));
  budget = markUnknown(budget, 'request-1');
  assert.throws(() => reserveBudget(budget, 'request-2', 31));
  budget = settleBudget(budget, 'request-1', 40);
  budget = reserveBudget(budget, 'request-2', 60);
  budget = stopBudget(budget);
  assert.throws(() => reserveBudget(budget, 'request-3', 1));
  assert.deepEqual(settleBudget(budget, 'request-1', 40), budget);
  assert.throws(() => settleBudget(budget, 'request-1', 41));
});

test('reported AI overrun is retained and blocks further reservations', () => {
  let budget = reserveBudget(createBudget(100), 'a', 80);
  budget = settleBudget(budget, 'a', 120);
  assert.equal(budget.requests[0].actual, 120);
  assert.equal(budget.stopped, true);
  assert.throws(() => reserveBudget(budget, 'b', 1));
});

test('paid intelligence estimates separate proposed revenue from maximum provider cost', () => {
  const plan = { monthlyFee: 500, subscribers: 10, requestsPerSubscriber: 20, maxRequestCost: 15 };
  assert.deepEqual(estimateIntelligencePlan(plan), { revenue: 5000, maximumCost: 3000, contribution: 2000 });
  assert.equal(estimateIntelligencePlan({ ...plan, maxRequestCost: 30 }).contribution, -1000);
  assert.equal(estimateIntelligencePlan({ ...plan, subscribers: 0 }).revenue, 0);
  assert.throws(() => estimateIntelligencePlan({ ...plan, requestsPerSubscriber: 101 }));
  assert.throws(() => estimateIntelligencePlan({ ...plan, monthlyFee: -1 }));
});

test('the study rejects additional distinct requests at its storage limit', () => {
  let budget = createBudget(1001);
  for (let index = 0; index < 1000; index++) budget = reserveBudget(budget, `request-${index}`, 1);
  assert.equal(reserveBudget(budget, 'request-0', 1), budget);
  assert.throws(() => reserveBudget(budget, 'request-1000', 1));
});

test('zero budget denies admission and unknown reservations survive repeated reconciliation', () => {
  assert.throws(() => reserveBudget(createBudget(0), 'a', 1));
  let budget = reserveBudget(createBudget(10), 'a', 10);
  budget = markUnknown(budget, 'a');
  assert.equal(budget.requests[0].state, 'unknown');
  assert.deepEqual(markUnknown(budget, 'a'), budget);
  assert.throws(() => reserveBudget(budget, 'b', 1));
  budget = settleBudget(budget, 'a', 0);
  assert.equal(reserveBudget(budget, 'b', 10).requests.length, 2);
  assert.throws(() => markUnknown(budget, 'a'));
  assert.throws(() => settleBudget(budget, 'missing', 0));
  assert.throws(() => markUnknown(budget, 'missing'));
  const stopped = stopBudget(createBudget(100));
  assert.equal(stopped.stopped, true);
  assert.throws(() => reserveBudget(stopped, 'new', 1));
});
