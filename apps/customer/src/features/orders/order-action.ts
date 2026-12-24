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
type OrderFacts = Pick<Order, 'id' | 'revision' | 'status' | 'paymentStatus' | 'totalMinor' | 'currency' |
  'handoverMethod' | 'deliveryStatus'>;
type Slot = { read: (key: string) => string | null; write: (key: string, value: string | null) => void };

const scopePattern = /^[a-f0-9]{64}$/;
const requestPattern = /^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/;
const revisionPattern = /^[1-9][0-9]{0,18}$/;
const safeId = (value: unknown): value is number => Number.isSafeInteger(value) && Number(value) > 0;
const activeOrder = (order: OrderFacts) => ['pending', 'accepted', 'ready'].includes(order.status);

export function canCancelOrder(order: OrderFacts): boolean {
  return order.status === 'pending' || (order.status === 'ready' && order.handoverMethod !== 'pickup' &&
    (!order.deliveryStatus || order.deliveryStatus === 'expired'));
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
  if (order.id !== action.orderId || order.currency !== action.currency || order.totalMinor !== action.totalMinor) {
    return 'review';
  }
  if (action.kind === 'cancel') {
    if (order.status === 'cancelled') return 'confirmed';
    return order.revision === action.revision && canCancelOrder(order) ? 'retry' : 'stopped';
  }
  if (order.status !== 'cancelled' && order.status !== 'rejected' &&
      (order.paymentStatus === 'held' || order.paymentStatus === 'settled')) return 'confirmed';
  if (!activeOrder(order)) return 'stopped';
  return order.paymentStatus === 'unpaid' && order.revision === action.revision ? 'retry' : 'review';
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

export function removeOrderAction(slot: Slot, scope: string, partition: string, action: OrderAction): void {
  const commands = readOrderActions(slot, scope, partition);
  writeActions(slot, scope, partition, commands.filter(a =>
    a.orderId !== action.orderId || a.requestId !== action.requestId));
}
