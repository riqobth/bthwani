import { validStockCountInput, type StockCountInput } from '@bthwani/api-client';
import { createCommandSlot } from '../command-slot';
import type { StockTransferStorage } from './stock-transfer-slot';

type Pending = { storeId: number; itemId: number; input: StockCountInput };
function isPending(value: unknown, stockId: string): value is Pending {
  const v = value as Pending;
  return (
    !!v &&
    typeof v === 'object' &&
    Object.keys(v).length === 3 &&
    Number.isSafeInteger(v.storeId) &&
    v.storeId > 0 &&
    Number.isSafeInteger(v.itemId) &&
    v.itemId > 0 &&
    validStockCountInput(v.input) &&
    v.input.stockId === stockId
  );
}
export function stockCountSlot(scope: string, stockId: string, storage: StockTransferStorage, environment?: string) {
  return createCommandSlot<Pending>({
    prefix: 'bthwani.merchant.stock-count.v1.',
    scope,
    entityKey: stockId,
    storage,
    environment,
    validate: (v): v is Pending => isPending(v, stockId),
    requestId: (v) => v.input.requestId,
  });
}
