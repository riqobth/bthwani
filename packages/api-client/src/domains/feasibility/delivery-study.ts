import type { ClientContext } from '../../client-context';
import type { components } from '../../generated/api.generated';
import { ServiceError } from '../../service-error';
import type { Session } from '../identity/contracts';
import { record } from '../../validation/primitives';

type Schema = components['schemas'];
export type DeliveryStudyPlan = Schema['DeliveryStudyPlan'];
export type DeliveryStudyOffer = Schema['DeliveryStudyOffer'];
export type DeliveryStudyStore = Schema['DeliveryStudyStore'];
export type DeliveryStudySubscription = Schema['DeliveryStudySubscription'];
export type DeliveryStudyAction = Schema['DeliveryStudyAction'];
export type DeliveryStudyScenario = Schema['DeliveryStudyScenario'];
export type DeliveryStudyScenarioResult = Schema['DeliveryStudyScenarioResult'];

const key = (v: unknown): v is string => typeof v === 'string' && /^[a-z][a-z0-9-]{0,31}$/.test(v);
const number = (v: unknown, min: number, max: number): v is number =>
 typeof v === 'number' && Number.isSafeInteger(v) && v >= min && v <= max;
const text = (v: unknown): v is string => typeof v === 'string' && v.trim() === v && v.length > 0 && v.length <= 120;
function plan(value: unknown, operator: true): DeliveryStudyPlan;
function plan(value: unknown, operator?: false): DeliveryStudyOffer;
function plan(value: unknown, operator = false): DeliveryStudyPlan | DeliveryStudyOffer {
 if (!record(value) || Object.keys(value).length !== (operator ? 11 : 9) ||
  !key(value.id) || !text(value.name) || !number(value.price, 0, 1000000) ||
  !number(value.deliveries, 1, 1000) || !number(value.days, 1, 365) ||
  !number(value.minimum, 0, 1000000) || !number(value.revision, 1, 2147483647) ||
  typeof value.published !== 'boolean' || !Array.isArray(value.storeIds) ||
  value.storeIds.length < 1 || value.storeIds.length > 30 || !value.storeIds.every(key) ||
  new Set(value.storeIds).size !== value.storeIds.length ||
  (operator && (!number(value.fee, 0, 1000000) || !number(value.cost, 0, 1000000)))) throw new ServiceError(503);
 return value as DeliveryStudyPlan | DeliveryStudyOffer;
}
function subscription(value: unknown): DeliveryStudySubscription {
 if (!record(value) || Object.keys(value).length !== 4 || typeof value.started !== 'string' ||
  typeof value.ends !== 'string' || !Number.isFinite(Date.parse(value.started)) ||
  !Number.isFinite(Date.parse(value.ends)) || Date.parse(value.ends) <= Date.parse(value.started) ||
  typeof value.cancelled !== 'boolean') throw new ServiceError(503);
 return { plan: plan(value.plan), started: value.started, ends: value.ends, cancelled: value.cancelled };
}
function scenario(value: unknown): DeliveryStudyScenarioResult {
 if (!record(value) || !record(value.estimate) || Object.keys(value).some(k => !['estimate', 'subscription'].includes(k)))
  throw new ServiceError(503);
 const e = value.estimate;
 if (Object.keys(e).length !== 7 || !number(e.covered, 0, 1000) ||
  !['savings', 'margin', 'maximumCost', 'savingsAtZero', 'savingsAtCapacity'].every(k =>
   number(e[k], -1000000000, 1000000000)) ||
  !(e.breakEven === null || number(e.breakEven, 0, 1000))) throw new ServiceError(503);
 if (value.subscription !== undefined) {
  const s = value.subscription;
  if (!record(s) || Object.keys(s).length !== 5 || !number(s.startsDay, 0, 36500) ||
   !number(s.endsDay, 1, 36865) || s.endsDay <= s.startsDay || typeof s.cancelled !== 'boolean' ||
   typeof s.renewalConsent !== 'boolean' || !Array.isArray(s.orders) || s.orders.length > 1000 ||
   !s.orders.every(key) || new Set(s.orders).size !== s.orders.length) throw new ServiceError(503);
 }
 return value as DeliveryStudyScenarioResult;
}

export function deliveryStudyOperations({api, headers, writeHeaders, bounded}: ClientContext) {
 return {
  deliveryStudyStores: (s: Session) => bounded(async signal => {
   const r = await api.GET('/development/delivery-study/stores', {signal, headers: headers(s)});
   if (!r.response.ok) throw new ServiceError(r.response.status);
   if (!Array.isArray(r.data) || r.data.length < 1 || r.data.length > 30 ||
    !r.data.every(v => record(v) && Object.keys(v).length === 2 && key(v.id) && text(v.name)) ||
    new Set(r.data.map(v => v.id)).size !== r.data.length) throw new ServiceError(503);
   return r.data;
  }),
  deliveryStudyPlans: (s: Session) => bounded(async signal => {
   const r = await api.GET('/development/delivery-study', {signal, headers: headers(s)});
   if (!r.response.ok) throw new ServiceError(r.response.status);
   if (!Array.isArray(r.data) || r.data.length > 30) throw new ServiceError(503);
   return r.data.map(v => plan(v));
  }),
  operatorDeliveryStudyPlans: (s: Session) => bounded(async signal => {
   const r = await api.GET('/development/delivery-study/operator', {signal, headers: headers(s)});
   if (!r.response.ok) throw new ServiceError(r.response.status);
   if (!Array.isArray(r.data) || r.data.length > 30) throw new ServiceError(503);
   return r.data.map(v => plan(v, true));
  }),
  updateDeliveryStudyPlan: (s: Session, p: DeliveryStudyPlan) => bounded(async signal => {
   plan(p, true);
   const {price, deliveries, days, minimum, fee, cost, storeIds, published, revision} = p;
   const r = await api.PUT('/development/delivery-study/operator/{id}', {
    signal, headers: writeHeaders(s), params: {path: {id: p.id}},
    body: {price, deliveries, days, minimum, fee, cost, storeIds, published, revision},
   });
   if (!r.response.ok) throw new ServiceError(r.response.status);
   const saved = plan(r.data, true);
   if (saved.id !== p.id || saved.revision !== revision + 1) throw new ServiceError(503);
   return saved;
  }),
  deliveryStudySubscription: (s: Session) => bounded(async signal => {
   const r = await api.GET('/development/delivery-study/subscription', {signal, headers: headers(s)});
   if (r.response.status === 404) return null;
   if (!r.response.ok) throw new ServiceError(r.response.status);
   return subscription(r.data);
  }),
  startDeliveryStudy: (s: Session, p: DeliveryStudyOffer) => bounded(async signal => {
   plan(p);
   const r = await api.POST('/development/delivery-study/subscription', {signal, headers: writeHeaders(s),
    body: {planId: p.id, revision: p.revision, consent: true}});
   if (!r.response.ok) throw new ServiceError(r.response.status);
   const saved = subscription(r.data);
   if (saved.plan.id !== p.id || saved.plan.revision !== p.revision) throw new ServiceError(503);
   return saved;
  }),
  cancelDeliveryStudy: (s: Session) => bounded(async signal => {
   const r = await api.POST('/development/delivery-study/cancel', {signal, headers: writeHeaders(s)});
   if (!r.response.ok) throw new ServiceError(r.response.status);
   const saved = subscription(r.data);
   if (!saved.cancelled) throw new ServiceError(503);
   return saved;
  }),
  evaluateDeliveryStudy: (s: Session, input: DeliveryStudyScenario) => bounded(async signal => {
   const r = await api.POST('/development/delivery-study/operator/scenario', {signal, headers: writeHeaders(s), body: input});
   if (!r.response.ok) throw new ServiceError(r.response.status);
   return scenario(r.data);
  }),
  previewDeliveryStudyOrderFee: (
   s: Session,
   input: {storeId: string; orderId?: string; subtotalMinor: number; baseDeliveryFeeMinor: number; consume?: boolean},
  ) => bounded(async signal => {
   const r = await api.POST('/development/delivery-study/preview-order-fee', {
    signal,
    headers: writeHeaders(s),
    body: input,
   });
   if (!r.response.ok) throw new ServiceError(r.response.status);
   const data = r.data;
   if (data?.syntheticOnly !== true || data.commercialActivationPending !== true) {
    throw new ServiceError(503);
   }
   return data;
  }),
  spinDeliveryStudyWheel: (s: Session) => bounded(async signal => {
   const r = await api.POST('/development/delivery-study/wheel-spin', {
    signal,
    headers: writeHeaders(s),
   });
   if (!r.response.ok) throw new ServiceError(r.response.status);
   const data = r.data;
   if (data?.syntheticOnly !== true || data.commercialActivationPending !== true ||
    !number(data.prizeUnits,0,1000000) || !number(data.remainingBudgetUnits,0,1000000)) {
    throw new ServiceError(503);
   }
   return data;
  }),
 };
}
