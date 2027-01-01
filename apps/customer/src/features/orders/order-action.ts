import type { Order } from '@bthwani/api-client';

export type OrderActionKind = 'pay' | 'cancel';
export type OrderAction = {
  orderId: number;
  kind: OrderActionKind;
  revision: string;
  totalMinor: number;
  currency: string;
  requestId: string;
};
export type OrderActionResult = 'confirmed' | 'retry' | 'stopped' | 'review' | 'unavailable';
export type PaymentAttempt = {
  orderId: number;
  requestId: string;
  state: 'absent' | 'held' | 'released' | 'settled';
  terms: { revision: string; totalMinor: number; currency: string } | null;
  holdEntryId: number | null;
  releaseEntryId: number | null;
  settlementEntryId: number | null;
};
type OrderFacts = Pick<Order, 'id' | 'revision' | 'status' | 'paymentStatus' | 'totalMinor' | 'currency' |
  'handoverMethod' | 'deliveryStatus'>;
type Slot = { read: (key: string) => string | null; write: (key: string, value: string | null) => void };

const scopePattern = /^[a-f0-9]{64}$/;
const requestPattern = /^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/;
const revisionPattern = /^[1-9][0-9]{0,18}$/;
const safeId = (value: unknown): value is number => Number.isSafeInteger(value) && Number(value) > 0;
const activeOrder = (order: OrderFacts) => ['pending', 'accepted', 'ready'].includes(order.status);

export function canPayOrder(order:Order):boolean {
  return activeOrder(order)&&order.paymentStatus==='unpaid'&&order.totalMinor>0&&
    (!order.paymentSplit||order.paymentSplit.state==='unpaid');
}

export function canCancelOrder(order: OrderFacts): boolean {
  // The server checks the captured policy, custody and financial evidence.
  return activeOrder(order);
}

function validAction(value: unknown): value is OrderAction {
  if (!value || typeof value !== 'object' || Array.isArray(value)) return false;
  const a = value as Record<string, unknown>;
  return Object.keys(a).length === 6 && safeId(a.orderId) && (a.kind === 'pay' || a.kind === 'cancel') &&
    typeof a.revision === 'string' && revisionPattern.test(a.revision) &&
    Number.isSafeInteger(a.totalMinor) && Number(a.totalMinor) >= 0 &&
    typeof a.currency === 'string' && /^[A-Z]{3}$/.test(a.currency) &&
    typeof a.requestId === 'string' && requestPattern.test(a.requestId);
}

export function makeOrderAction(order: OrderFacts, kind: OrderActionKind, requestId: string): OrderAction {
  const action = { orderId: order.id, kind, revision: order.revision, totalMinor: order.totalMinor,
    currency: order.currency, requestId };
  if (!validAction(action) || (kind === 'pay' && (!activeOrder(order) || order.paymentStatus !== 'unpaid' ||
    order.totalMinor <= 0)) || (kind === 'cancel' && !canCancelOrder(order))) {
    throw new Error('Invalid order action');
  }
  return action;
}

// A missing or different projection cannot establish the original outcome.
export function classifyOrderAction(action: OrderAction, order: OrderFacts | null): OrderActionResult {
  if (!order) return 'unavailable';
  if (action.kind !== 'cancel') return 'review';
  if (order.id !== action.orderId || order.currency !== action.currency || order.totalMinor !== action.totalMinor) {
    return 'review';
  }
  if (order.status === 'cancelled') return 'confirmed';
  return order.revision === action.revision && canCancelOrder(order) ? 'retry' : 'stopped';
}

// Payment identity comes from the Finance attempt, including after release or
// settlement. An order's payment state alone cannot identify this request.
export function classifyOrderPaymentAttempt(
  action: OrderAction, order: OrderFacts | null, attempt: PaymentAttempt | undefined,
): OrderActionResult {
  if (!order || !attempt) return 'unavailable';
  if (action.kind !== 'pay' || order.id !== action.orderId ||
      attempt.orderId !== action.orderId || attempt.requestId !== action.requestId) return 'review';
  if (attempt.state !== 'absent' && (!attempt.terms ||
      attempt.terms.revision !== action.revision || attempt.terms.totalMinor !== action.totalMinor ||
      attempt.terms.currency !== action.currency || !safeId(attempt.holdEntryId))) return 'review';
  if (order.totalMinor !== action.totalMinor || order.currency !== action.currency) return 'review';
  if (attempt.state === 'released') {
    return safeId(attempt.releaseEntryId) && order.paymentStatus === 'released' ? 'stopped' : 'review';
  }
  if (attempt.state === 'held' || attempt.state === 'settled') {
    const expected = attempt.state === 'held' ? 'held' : 'settled';
    return order.paymentStatus === expected && (expected !== 'settled' || safeId(attempt.settlementEntryId)) &&
      order.status !== 'cancelled' && order.status !== 'rejected' ? 'confirmed' : 'review';
  }
  return activeOrder(order) && order.paymentStatus === 'unpaid' && order.revision === action.revision
    ? 'retry' : 'review';
}

// Closing a reviewed checkpoint never submits a payment. An absent attempt or
// an exact recorded attempt can be acknowledged after a conflicting projection.
export function canDismissPaymentReview(
  action: OrderAction, order: OrderFacts | null, attempt: PaymentAttempt | undefined,
): boolean {
  if (!order || !attempt || action.kind !== 'pay' || order.id !== action.orderId ||
      attempt.orderId !== action.orderId || attempt.requestId !== action.requestId) return false;
  if (attempt.state === 'absent' && order.status === 'pending' && order.paymentStatus === 'unpaid') return false;
  if (attempt.state !== 'absent' && (!attempt.terms || attempt.terms.revision !== action.revision ||
      attempt.terms.totalMinor !== action.totalMinor || attempt.terms.currency !== action.currency ||
      !safeId(attempt.holdEntryId))) return false;
  return classifyOrderPaymentAttempt(action, order, attempt) === 'review';
}

// A pending cancellation can safely fence an unresolved payment. The server
// serializes both writes on the order and releases a hold that committed first.
export function canCancelPendingPayment(
  action: OrderAction, order: OrderFacts | null, attempt: PaymentAttempt | undefined,
): order is OrderFacts {
  return action.kind === 'pay' && !!order && !!attempt && order.id === action.orderId &&
    order.status === 'pending' && order.paymentStatus === 'unpaid' &&
    attempt.orderId === action.orderId && attempt.requestId === action.requestId && attempt.state === 'absent' &&
    attempt.terms === null && attempt.holdEntryId === null && attempt.releaseEntryId === null &&
    attempt.settlementEntryId === null;
}

function storageKey(scope: string, partition: string): string {
  if (!scopePattern.test(scope) || !partition || partition.length > 512) throw new Error('Invalid account scope');
  // Encode UTF-16 code units to keep native SecureStore keys portable and
  // distinguish environments even when they share the same account scope.
  const environment = Array.from({ length: partition.length }, (_, i) =>
    partition.charCodeAt(i).toString(16).padStart(4, '0')).join('');
  return `bthwani.customer.order-actions.v1.${scope}.${environment}`;
}

export function readOrderActions(slot: Slot, scope: string, partition: string): OrderAction[] {
  const raw = slot.read(storageKey(scope, partition));
  if (raw === null) return [];
  if (raw.length > 4096) throw new Error('Invalid order action checkpoint');
  const data: unknown = JSON.parse(raw);
  if (!data || typeof data !== 'object' || Array.isArray(data)) throw new Error('Invalid order action checkpoint');
  const record = data as Record<string, unknown>;
  if (Object.keys(record).length !== 3 || record.version !== 1 || record.partition !== partition ||
      !Array.isArray(record.commands) || record.commands.length > 8 || !record.commands.every(validAction) ||
      new Set(record.commands.map(a => a.orderId)).size !== record.commands.length) {
    throw new Error('Invalid order action checkpoint');
  }
  return record.commands;
}

function writeActions(slot: Slot, scope: string, partition: string, commands: OrderAction[]): void {
  slot.write(storageKey(scope, partition), commands.length ? JSON.stringify({ version: 1, partition, commands }) : null);
}

export function saveOrderAction(slot: Slot, scope: string, partition: string, action: OrderAction): void {
  if (!validAction(action)) throw new Error('Invalid order action');
  const commands = readOrderActions(slot, scope, partition);
  if (commands.some(a => a.orderId === action.orderId) || commands.length >= 8) {
    throw new Error('An order action is already pending');
  }
  writeActions(slot, scope, partition, [...commands, action]);
}

export function supersedePaymentWithCancellation(
  slot: Slot, scope: string, partition: string, original: OrderAction, cancellation: OrderAction,
): void {
  if (!validAction(original) || !validAction(cancellation) || original.kind !== 'pay' ||
      cancellation.kind !== 'cancel' || cancellation.orderId !== original.orderId ||
      cancellation.requestId === original.requestId) throw new Error('Invalid replacement action');
  const commands = readOrderActions(slot, scope, partition);
  const index = commands.findIndex(a => a.orderId === original.orderId && a.requestId === original.requestId &&
    a.kind === original.kind && a.revision === original.revision && a.totalMinor === original.totalMinor &&
    a.currency === original.currency);
  if (index < 0) throw new Error('The original payment checkpoint changed');
  commands[index] = cancellation;
  writeActions(slot, scope, partition, commands);
}

export function removeOrderAction(slot: Slot, scope: string, partition: string, action: OrderAction): void {
  const commands = readOrderActions(slot, scope, partition);
  writeActions(slot, scope, partition, commands.filter(a =>
    a.orderId !== action.orderId || a.requestId !== action.requestId));
}
