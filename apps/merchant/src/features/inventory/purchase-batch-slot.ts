import { validPurchaseBatchInput, type PurchaseBatchInput } from '@bthwani/api-client';
import { createCommandSlot } from '../command-slot';
import type { StockTransferStorage } from './stock-transfer-slot';

export function purchaseBatchSlot(scope: string, storeId: number, storage: StockTransferStorage, environment?: string) {
  return createCommandSlot<PurchaseBatchInput>({
    prefix: 'bthwani.merchant.purchase-batch.v1.',
    scope,
    entityKey: storeId,
    storage,
    environment,
    validate: validPurchaseBatchInput,
    requestId: (v) => v.requestId,
  });
}
