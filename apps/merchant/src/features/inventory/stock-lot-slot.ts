import { validStockLotAdjustment, type StockLotAdjustmentInput } from '@bthwani/api-client';
import { createCommandSlot } from '../command-slot';
import type { StockTransferStorage } from './stock-transfer-slot';

type Pending = { storeId: number; itemId: number; input: StockLotAdjustmentInput };
function isPending(value: unknown): value is Pending {
  const v = value as Pending;
  return (
    !!v &&
    typeof v === 'object' &&
    Object.keys(v).length === 3 &&
    Number.isSafeInteger(v.storeId) &&
    v.storeId > 0 &&
    Number.isSafeInteger(v.itemId) &&
    v.itemId > 0 &&
    validStockLotAdjustment(v.input)
  );
}
export function stockLotSlot(scope: string, root: string, storage: StockTransferStorage, environment?: string) {
  return createCommandSlot<Pending>({
    prefix: 'bthwani.merchant.stock-lot.v1.',
    scope,
    entityKey: root,
    storage,
    environment,
    validate: isPending,
    requestId: (v) => v.input.requestId,
  });
}
