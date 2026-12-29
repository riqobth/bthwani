import type {StockLotAdjustmentInput,StockLotBalance,UnsafeLotStopInput} from './contracts';
import { ServiceError } from "../../service-error";
import { isIsoDate as validIsoDate, isNonNilUuid, record, validDraftText } from "../../validation/primitives";
import { quantity, validLotCode } from "./inventory-primitives-validation";

const lotReason = (v: unknown) => v === 'expired' || v === 'damaged' || v === 'count_difference';

export function validStockLotAdjustment(v: unknown): v is StockLotAdjustmentInput {
  return (
    record(v) &&
    Object.keys(v).length === 6 &&
    isNonNilUuid(v.requestId) &&
    isNonNilUuid(v.stockId) &&
    isNonNilUuid(v.lotId) &&
    quantity(v.expectedQuantity) &&
    quantity(v.quantity) &&
    v.quantity <= v.expectedQuantity &&
    lotReason(v.reason)
  );
}

export function parseLotBalance(v: unknown): StockLotBalance {
  if (
    !record(v) ||
    !isNonNilUuid(v.id) ||
    !isNonNilUuid(v.lotId) ||
    !isNonNilUuid(v.stockId) ||
    (v.branchId !== null && !isNonNilUuid(v.branchId)) ||
    !validLotCode(v.code) ||
    (v.expiresOn !== null && !validIsoDate(v.expiresOn)) ||
    typeof v.unit !== 'string' ||
    !v.unit ||
    !validDraftText(v.unit) ||
    typeof v.quantity!=='number'||!Number.isSafeInteger(v.quantity)||v.quantity<0||v.quantity>2147483647||
    typeof v.stopped !== 'boolean'
  )
    throw new ServiceError(503);
  return v as StockLotBalance;
}

export function validUnsafeLotStop(v:unknown):v is UnsafeLotStopInput {
 return record(v)&&Object.keys(v).length===3&&isNonNilUuid(v.requestId)&&isNonNilUuid(v.lotId)&&
  typeof v.reason==='string'&&v.reason.trim()===v.reason&&Array.from(v.reason).length>=1&&
  Array.from(v.reason).length<=240&&validDraftText(v.reason);
}

export function validReviewedLots(lots: unknown[], next: unknown, after?: string): boolean {
  let previous = after ?? '';
  for (const lot of lots) {
    if (
      !record(lot) ||
      Object.keys(lot).length !== 6 ||
      !isNonNilUuid(lot.lotId) ||
      lot.lotId <= previous ||
      !validLotCode(lot.code) ||
      typeof lot.unit !== 'string' ||
      !lot.unit ||
      Array.from(lot.unit).length > 40 ||
      !validDraftText(lot.unit) ||
      typeof lot.stopped !== 'boolean' ||
      (lot.expiresOn === null ? !lot.stopped : !validIsoDate(lot.expiresOn)) ||
      !quantity(lot.quantity)
    )
      return false;
    previous = lot.lotId;
  }
  return next === null || (lots.length === 100 && next === previous);
}
