import {integer} from '../feasibility/study-integer.ts';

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
