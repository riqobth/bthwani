import type { ClientContext } from "../../client-context";
import type {BundleAssemblyInput} from './contracts';
import type {Session} from '../identity/contracts';
import { ServiceError } from "../../service-error";
import { storeId } from "../../validation/primitives";
import { integer, lowerUuid } from "./inventory-primitives-validation";
import { validBundleAssemblyInput, parseAssemblyReceipt } from "./inventory-bundles-validation";

export function bundleAssemblyOperations({ api, headers, writeHeaders, bounded }: ClientContext) {
  return {
    previewBundleAvailability: (s: Session, id: number, components: { itemId: number; quantity: number }[], branchId?: string) =>
      bounded(async (signal) => {
        if (
          !storeId(id) ||
          (branchId !== undefined && !lowerUuid(branchId)) ||
          !Array.isArray(components) ||
          components.length < 1 ||
          components.length > 50 ||
          components.some((c) => !c || !storeId(c.itemId) || !integer(c.quantity, 1, 10000)) ||
          new Set(components.map((c) => c.itemId)).size !== components.length
        )
          throw new ServiceError(400);
        const r = await api.POST('/stores/{id}/bundle-availability/preview', {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
          body: { components, ...(branchId ? { branchId } : {}) },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (
          !r.data ||
          Object.keys(r.data).length !== 1 ||
          !integer(r.data.maxBundles, 0, 2147483647)
        )
          throw new ServiceError(503);
        return r.data.maxBundles;
      }),
    assembleStoreBundle: (s: Session, id: number, input: BundleAssemblyInput) =>
      bounded(async (signal) => {
        if (!storeId(id) || !validBundleAssemblyInput(input)) throw new ServiceError(400);
        const r = await api.POST('/stores/{id}/bundle-assemblies', {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
          body: input,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const out = parseAssemblyReceipt(r.data, id, input.requestId);
        if (
          out.recipeId !== input.recipeId ||
          out.outputItemId !== input.outputItemId ||
          out.bundles !== input.bundles ||
          out.branchId !== input.branchId ||
          out.lotTrace?.output.code !== input.outputLotCode
        )
          throw new ServiceError(503);
        return out;
      }),
    bundleAssembly: (s: Session, id: number, requestId: string) =>
      bounded(async (signal) => {
        if (!storeId(id) || !lowerUuid(requestId)) throw new ServiceError(400);
        const r = await api.GET('/stores/{id}/bundle-assemblies/{requestId}', {
          signal,
          headers: headers(s),
          params: { path: { id, requestId } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseAssemblyReceipt(r.data, id, requestId);
      }),
  };
}
