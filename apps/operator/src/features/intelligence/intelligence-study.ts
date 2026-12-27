import {integer} from '../feasibility/study-integer.ts';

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
