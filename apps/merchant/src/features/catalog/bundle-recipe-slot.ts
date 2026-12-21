import { validBundleRecipeInput, type BundleRecipeInput } from '@bthwani/api-client';
import { createCommandSlot } from '../command-slot';
import type { StockTransferStorage } from '../inventory/stock-transfer-slot';

export function bundleRecipeSlot(scope: string, storeId: number, storage: StockTransferStorage, environment?: string) {
  return createCommandSlot<BundleRecipeInput>({
    prefix: 'bthwani.merchant.bundle-recipe.v1.',
    scope,
    entityKey: storeId,
    storage,
    environment,
    validate: validBundleRecipeInput,
    requestId: (v) => v.requestId,
    requireEmpty: true,
  });
}
