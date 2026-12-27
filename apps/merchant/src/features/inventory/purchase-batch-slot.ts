import { validPurchaseBatchInput, type PurchaseBatchInput } from '@bthwani/api-client';
import { createCommandSlot } from '../command-slot';
import type { CommandStorage } from '../command-slot';

export function purchaseBatchSlot(scope: string, storeId: number, storage: CommandStorage, environment?: string) {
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
