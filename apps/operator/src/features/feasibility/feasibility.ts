// Synthetic, in-memory scenarios for feasibility studies. No values authorize
// a subscription, publication, prize, provider call or financial posting.
function integer(value: number, min: number, max: number) {
  if (!Number.isSafeInteger(value) || value < min || value > max) throw new Error('قيمة خارج النطاق المسموح');
  return value;
}

export function estimateDelivery(input: { price: number; fee: number; cost: number; included: number; used: number }) {
  const price = integer(input.price, 0, 1_000_000);
  const fee = integer(input.fee, 0, 1_000_000);
  const cost = integer(input.cost, 0, 1_000_000);
  const included = integer(input.included, 1, 1_000);
  const used = integer(input.used, 0, 1_000);
  const covered = Math.min(included, used);
  return { covered, savings: covered * fee - price, margin: price - covered * cost, maximumCost: included * cost };
}

// First covered order count at which avoided fees meet the proposed price.
// A null result means the plan cannot break even within its coverage.
export function deliveryBreakEven(price: number, fee: number, included: number): number | null {
  integer(price, 0, 1_000_000);
  integer(fee, 0, 1_000_000);
  integer(included, 1, 1_000);
  if (price === 0) return 0;
  if (fee === 0) return null;
  const orders = Math.ceil(price / fee);
  return orders <= included ? orders : null;
}

type DeliveryPlan = {
  price: number; fee: number; cost: number; included: number;
  durationDays?: number; minimumSubtotal?: number; storeIds?: string[];
};
type DeliverySubscription = {
  plan: DeliveryPlan;
  startsDay: number;
  endsDay: number;
  state: 'active' | 'cancel_scheduled';
  renewalConsent: boolean;
  orders: string[];
};

export function startDeliveryPlan(plan: DeliveryPlan, consent: boolean, day: number, renewalConsent = false): DeliverySubscription {
  integer(day, 0, 36_500);
  estimateDelivery({ ...plan, used: 0 });
  if (!consent) throw new Error('يلزم قبول شروط الخطة التجريبية');
  const duration = integer(plan.durationDays ?? 30, 1, 365);
  if (day + duration > 36_500) throw new Error('مدة التجربة خارج النطاق');
  if (plan.minimumSubtotal !== undefined) integer(plan.minimumSubtotal, 0, 1_000_000);
  if (plan.storeIds !== undefined && (plan.storeIds.length < 1 || plan.storeIds.length > 100
    || new Set(plan.storeIds).size !== plan.storeIds.length
    || plan.storeIds.some(id => !/^[a-zA-Z0-9_-]{1,64}$/.test(id)))) {
    throw new Error('اختر متاجر تجريبية صالحة للخطة');
  }
  const { price, fee, cost, included } = plan;
  const snapshot = { price, fee, cost, included,
    ...(plan.durationDays === undefined ? {} : { durationDays: duration }),
    ...(plan.minimumSubtotal === undefined ? {} : { minimumSubtotal: plan.minimumSubtotal }),
    ...(plan.storeIds === undefined ? {} : { storeIds: [...plan.storeIds] }),
  };
  return { plan: snapshot, startsDay: day, endsDay: day + duration, state: 'active', renewalConsent, orders: [] };
}

export function useDeliveryPlan(subscription: DeliverySubscription, order: string, day: number, eligible: boolean,
  details?: { storeId: string; subtotal: number }): DeliverySubscription {
  integer(day, 0, 36_500);
  if (!/^[a-zA-Z0-9_-]{1,64}$/.test(order) || !eligible) throw new Error('الطلب غير مؤهل للتغطية');
  if (subscription.plan.storeIds && (!details || !subscription.plan.storeIds.includes(details.storeId)))
    throw new Error('المتجر غير مشمول بالخطة التجريبية');
  if (subscription.plan.minimumSubtotal !== undefined
    && (!details || integer(details.subtotal, 0, 1_000_000) < subscription.plan.minimumSubtotal))
    throw new Error('قيمة الطلب أقل من الحد التجريبي');
  if (day < subscription.startsDay) throw new Error('لم تبدأ مدة الخطة');
  if (subscription.orders.includes(order)) return subscription;
  if (day >= subscription.endsDay) throw new Error('انتهت مدة الخطة');
  if (subscription.orders.length >= subscription.plan.included) throw new Error('اكتملت التوصيلات المشمولة');
  return { ...subscription, orders: [...subscription.orders, order] };
}

export function cancelDeliveryPlan(subscription: DeliverySubscription, day: number): DeliverySubscription {
  integer(day, 0, 36_500);
  if (day < subscription.startsDay || day >= subscription.endsDay) throw new Error('الخطة غير نشطة');
  return { ...subscription, state: 'cancel_scheduled' };
}

export function renewDeliveryPlan(subscription: DeliverySubscription, day: number, consent: boolean): DeliverySubscription {
  integer(day, 0, 36_500);
  if (subscription.state !== 'active' || !subscription.renewalConsent || !consent || day < subscription.endsDay)
    throw new Error('التجديد غير متاح دون موافقة سابقة وتأكيد الشروط');
  return startDeliveryPlan(subscription.plan, true, day, true);
}

export const wheelPrizes = [
  { until: 7000, amount: 0 },
  { until: 9500, amount: 100 },
  { until: 10000, amount: 300 },
] as const;

export function estimateWheel(spins: number) {
  integer(spins, 0, 1_000_000);
  const weighted = wheelPrizes.reduce((sum, prize, index) =>
    sum + prize.amount * (prize.until - (wheelPrizes[index - 1]?.until ?? 0)), 0);
  return { expected: spins * weighted / 10000, maximum: spins * Math.max(...wheelPrizes.map(prize => prize.amount)) };
}

type Wheel = { spent: number; draws: { participant: string; prize: number }[] };

export function drawWheel(state: Wheel, participant: string, roll: number, budget: number): Wheel {
  integer(roll, 0, 9999);
  integer(budget, 0, 1_000_000);
  const id = participant.trim();
  if (!/^[a-zA-Z0-9_-]{1,64}$/.test(id)) throw new Error('أدخل معرّف مشارك تجريبيًا صالحًا');
  if (state.draws.length >= 1000) throw new Error('بلغت التجربة حد المشاركات');
  if (state.draws.some(draw => draw.participant === id)) throw new Error('شارك هذا المستخدم في الفترة الحالية');
  // Check the largest possible award before drawing so the budget cannot bias odds.
  if (budget - state.spent < estimateWheel(1).maximum) throw new Error('الميزانية المتبقية لا تغطي أكبر جائزة محتملة');
  const prize = wheelPrizes.find(tier => roll < tier.until)?.amount;
  if (prize === undefined) throw new Error('تعذر تحديد الجائزة');
  return { spent: state.spent + prize, draws: [...state.draws, { participant: id, prize }] };
}

export const listingCategories = ['goods', 'vehicles', 'property', 'services'] as const;
export type ListingCategory = typeof listingCategories[number];
type ListingInput = { title: string; category: ListingCategory; city: string };
export type Listing = ListingInput & {
  state: 'draft' | 'pending' | 'published' | 'rejected' | 'expired';
  expiresDay: number;
  inquiries: number;
};
export type ListingAction = 'submit' | 'approve' | 'reject' | 'inquire' | 'expire';

export function createListing(input: ListingInput, expiresDay: number): Listing {
  const title = input.title.trim();
  const city = input.city.trim();
  integer(expiresDay, 1, 365);
  if (title.length < 5 || title.length > 100 || city.length < 2 || city.length > 60
    || !listingCategories.includes(input.category)) throw new Error('أكمل العنوان والفئة والمدينة ضمن الحدود');
  return { title, city, category: input.category, state: 'draft', expiresDay, inquiries: 0 };
}

export function changeListing(listing: Listing, action: ListingAction, day: number): Listing {
  integer(day, 0, 365);
  if (action === 'submit' && (listing.state === 'draft' || listing.state === 'rejected') && day < listing.expiresDay)
    return { ...listing, state: 'pending' };
  if (action === 'approve' && listing.state === 'pending' && day < listing.expiresDay)
    return { ...listing, state: 'published' };
  if (action === 'reject' && listing.state === 'pending') return { ...listing, state: 'rejected' };
  if (action === 'inquire' && listing.state === 'published' && day < listing.expiresDay)
    return { ...listing, inquiries: listing.inquiries + 1 };
  if (action === 'expire' && listing.state === 'published' && day >= listing.expiresDay)
    return { ...listing, state: 'expired' };
  throw new Error('الإجراء غير متاح في الحالة الحالية');
}

type BudgetRequest = { id: string; reserved: number; state: 'reserved' | 'unknown' | 'settled'; actual?: number };
export type Budget = { limit: number; stopped: boolean; requests: BudgetRequest[] };

export function createBudget(limit: number): Budget {
  return { limit: integer(limit, 0, 1_000_000), stopped: false, requests: [] };
}

export function budgetUsed(budget: Budget): number {
  return budget.requests.reduce((total, request) => total +
    (request.state === 'settled' ? (request.actual ?? 0) : request.reserved), 0);
}

export function reserveBudget(budget: Budget, id: string, amount: number): Budget {
  integer(amount, 1, 1_000_000);
  if (!/^[a-zA-Z0-9_-]{1,64}$/.test(id)) throw new Error('معرّف الطلب غير صالح');
  const previous = budget.requests.find(request => request.id === id);
  if (previous) {
    if (previous.reserved !== amount) throw new Error('معرّف الطلب مستخدم بمبلغ مختلف');
    return budget;
  }
  if (budget.requests.length >= 1000) throw new Error('بلغت التجربة حد الطلبات');
  if (budget.stopped || amount > budget.limit - budgetUsed(budget)) throw new Error('الميزانية لا تسمح بطلب جديد');
  return { ...budget, requests: [...budget.requests, { id, reserved: amount, state: 'reserved' }] };
}

export function markUnknown(budget: Budget, id: string): Budget {
  const request = budget.requests.find(item => item.id === id);
  if (!request || request.state === 'settled') throw new Error('لا يوجد حجز قابل للمطابقة');
  return { ...budget, requests: budget.requests.map(item => item.id === id ? { ...item, state: 'unknown' } : item) };
}

export function settleBudget(budget: Budget, id: string, actual: number): Budget {
  integer(actual, 0, 1_000_000);
  const request = budget.requests.find(item => item.id === id);
  if (!request) throw new Error('الطلب غير موجود');
  if (request.state === 'settled') {
    if (request.actual !== actual) throw new Error('تعارض في نتيجة المطابقة');
    return budget;
  }
  return { ...budget, stopped: budget.stopped || actual > request.reserved,
    requests: budget.requests.map(item => item.id === id ? { ...item, state: 'settled', actual } : item) };
}

export function stopBudget(budget: Budget): Budget {
  return { ...budget, stopped: true };
}

export function estimateIntelligencePlan(input: {
  monthlyFee: number; subscribers: number; requestsPerSubscriber: number; maxRequestCost: number;
}) {
  const fee = integer(input.monthlyFee, 0, 1_000_000);
  const subscribers = integer(input.subscribers, 0, 10_000);
  const requests = integer(input.requestsPerSubscriber, 1, 100);
  const cost = integer(input.maxRequestCost, 0, 10_000);
  const revenue = fee * subscribers;
  const maximumCost = subscribers * requests * cost;
  return { revenue, maximumCost, contribution: revenue - maximumCost };
}
