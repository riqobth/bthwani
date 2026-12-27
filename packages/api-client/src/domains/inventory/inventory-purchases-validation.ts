import type {PurchaseBatch,PurchaseBatchInput,PurchaseDeliveryRejection,PurchaseDeliveryRejectionInput,PurchaseLot,PurchaseLotInput,PurchaseOrderCancellationInput} from './contracts';
import { ServiceError } from "../../service-error";
import { isIsoDate as validIsoDate, isNonNilUuid, record, storeId, validDraftText } from "../../validation/primitives";
import { validStockReceiptInput } from "./stock-validation";
import { quantity, validLotCode } from "./inventory-primitives-validation";

export function validPurchaseCancellationInput(v: unknown): v is PurchaseOrderCancellationInput {
  return record(v) && Object.keys(v).length === 3 && isNonNilUuid(v.requestId) &&
    isNonNilUuid(v.stockId) && quantity(v.quantity);
}

export function validPurchaseBatchInput(v: unknown): v is PurchaseBatchInput {
  if (
    !record(v) ||
    Object.keys(v).length !== 3 ||
    !isNonNilUuid(v.requestId) ||
    !isNonNilUuid(v.supplierId) ||
    !Array.isArray(v.lines) ||
    v.lines.length < 1 ||
    v.lines.length > 50
  )
    return false;
  const ids = new Set<number>();
  return v.lines.every((l) => {
    if (!record(l) || Object.keys(l).length !== 2 || !storeId(l.itemId) || !quantity(l.quantity) || ids.has(l.itemId))
      return false;
    ids.add(l.itemId);
    return true;
  });
}

export function parseBatch(v: unknown, id: number): PurchaseBatch {
  if (
    !record(v) ||
    !isNonNilUuid(v.id) ||
    !isNonNilUuid(v.requestId) ||
    !isNonNilUuid(v.supplierId) ||
    v.storeId !== id ||
    typeof v.supplier !== 'string' ||
    !v.supplier ||
    Array.from(v.supplier).length > 120 ||
    !validDraftText(v.supplier) ||
    !Array.isArray(v.lines) ||
    v.lines.length < 1 ||
    v.lines.length > 50
  )
    throw new ServiceError(503);
  const items = new Set<number>(),
    orders = new Set<string>();
  for (const l of v.lines) {
    if (
      !record(l) ||
      !storeId(l.itemId) ||
      !isNonNilUuid(l.orderId) ||
      !isNonNilUuid(l.stockId) ||
      !quantity(l.quantity) ||
      typeof l.received !== 'number' ||
      !Number.isSafeInteger(l.received) ||
      l.received < 0 ||
      typeof l.cancelled !== 'number' ||
      !Number.isSafeInteger(l.cancelled) ||
      l.cancelled < 0 ||
      l.received + l.cancelled > l.quantity ||
      typeof l.unit !== 'string' ||
      !l.unit ||
      Array.from(l.unit).length > 40 ||
      !validDraftText(l.unit) ||
      items.has(l.itemId) ||
      orders.has(l.orderId)
    )
      throw new ServiceError(503);
    items.add(l.itemId);
    orders.add(l.orderId);
  }
  return v as PurchaseBatch;
}

export function validPurchaseLotInput(v: unknown): v is PurchaseLotInput {
  if (!record(v) || !validLotCode(v.lotCode) || (v.expiresOn !== undefined && !validIsoDate(v.expiresOn))) return false;
  const { lotCode, expiresOn, ...receipt } = v;
  return validStockReceiptInput(receipt);
}

export function parsePurchaseLot(v: unknown, item?: number): PurchaseLot {
  if (
    !record(v) ||
    !isNonNilUuid(v.requestId) ||
    !isNonNilUuid(v.orderId) ||
    !isNonNilUuid(v.stockId) ||
    !storeId(v.itemId) ||
    (item !== undefined && v.itemId !== item) ||
    !validLotCode(v.lotCode) ||
    (v.expiresOn !== null && !validIsoDate(v.expiresOn)) ||
    (v.branchId !== null && !isNonNilUuid(v.branchId)) ||
    !storeId(v.quantity) ||
    typeof v.reference !== 'string' ||
    !v.reference ||
    !validDraftText(v.reference) ||
    Array.from(v.reference).length > 120 ||
    typeof v.recordedAt !== 'string' ||
    !Number.isFinite(Date.parse(v.recordedAt))
  )
    throw new ServiceError(503);
  return v as PurchaseLot;
}

function rejectionText(v: unknown, max: number): v is string {
  return typeof v === 'string' && v.length > 0 && Array.from(v).length <= max && v.trim() === v && validDraftText(v);
}

export function validRejectionInput(v: unknown): v is PurchaseDeliveryRejectionInput {
  return (
    record(v) &&
    Object.keys(v).length === 5 &&
    isNonNilUuid(v.requestId) &&
    isNonNilUuid(v.stockId) &&
    quantity(v.quantity) &&
    rejectionText(v.reference, 120) &&
    rejectionText(v.reason, 240)
  );
}

export function validRejection(v: unknown): v is PurchaseDeliveryRejection {
  if (
    !record(v) ||
    Object.keys(v).length !== 7 ||
    !isNonNilUuid(v.orderId) ||
    typeof v.recordedAt !== 'string' ||
    !Number.isFinite(Date.parse(v.recordedAt))
  )
    return false;
  const { orderId: _orderId, recordedAt: _recordedAt, ...input } = v;
  return validRejectionInput(input);
}
