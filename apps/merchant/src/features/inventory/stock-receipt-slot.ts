import { validStockReceiptInput, type StockReceiptInput } from '@bthwani/api-client';
import { createCommandSlot } from '../command-slot';
import type { StockTransferStorage } from './stock-transfer-slot';

type Pending = { storeId: number; itemId: number; input: StockReceiptInput };
function isPending(value: unknown, stockId: string, branchId?: string): value is Pending {
  const v = value as Pending;
  return (
    !!v &&
    typeof v === 'object' &&
    Object.keys(v).length === 3 &&
    Number.isSafeInteger(v.storeId) &&
    v.storeId > 0 &&
    Number.isSafeInteger(v.itemId) &&
    v.itemId > 0 &&
    validStockReceiptInput(v.input) &&
    v.input.stockId === stockId &&
    v.input.branchId === branchId
  );
}
export function stockReceiptSlot(
  scope: string,
  stockId: string,
  storage: StockTransferStorage,
  environment?: string,
  branchId?: string,
) {
  return createCommandSlot<Pending>({
    prefix: 'bthwani.merchant.stock-receipt.v1.',
    scope,
    entityKey: branchId ? `${stockId}.${branchId}` : stockId,
    storage,
    environment,
    validate: (v): v is Pending => isPending(v, stockId, branchId),
    requestId: (v) => v.input.requestId,
  });
}
