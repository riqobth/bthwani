import { validBundleRecipeInput, type BundleRecipeInput } from '@bthwani/api-client';
import { createCommandSlot } from '../../../commands/command-slot';
import type { CommandStorage } from '../../../commands/command-slot';

export function bundleRecipeSlot(scope: string, storeId: number, storage: CommandStorage, environment?: string) {
  return createCommandSlot<BundleRecipeInput>({
    prefix: 'bthwani.merchant.bundle-recipe.v1.',
    scope,
    entityKey: storeId,
    storage,
    environment,
    validate: validBundleRecipeInput,
    requestId: (v) => v.requestId,
  });
}
