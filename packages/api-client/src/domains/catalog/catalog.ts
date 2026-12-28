import type { ClientContext } from "../../client-context";
import type {UpdateCatalogItemInput} from './contracts';
import type {Session} from '../identity/contracts';
import { ServiceError } from "../../service-error";
import { parseCatalogItem, parseCatalogItems, validateCatalogInput } from "./catalog-validation";
import { storeId } from "../../validation/primitives";

export function catalogOperations({ api, headers, writeHeaders, bounded }: ClientContext) {
  return {
    items: (s: Session, id: number) =>
      bounded(async (signal) => {
        if (!storeId(id)) throw new ServiceError(400);
        const r = await api.GET("/stores/{id}/items", {
          signal,
          headers: headers(s),
          params: { path: { id } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const rows = parseCatalogItems(r.data);
        if (rows.some((item) => item.storeId !== id)) throw new ServiceError(503);
        return rows;
      }),
    updateItem: (s: Session, id: number, itemId: number, body: UpdateCatalogItemInput) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(itemId)) throw new ServiceError(400);
        validateCatalogInput(body);
        const r = await api.PUT("/stores/{id}/items/{itemId}", {
          signal,
          headers: writeHeaders(s),
          params: { path: { id, itemId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const saved = parseCatalogItem(r.data);
        if (
          saved.id !== itemId ||
          saved.storeId !== id ||
          saved.revision === body.revision ||
          saved.priceMinor !== body.priceMinor ||
          saved.currency !== body.currency ||
          saved.available !== body.available
        )
          throw new ServiceError(503);
        return saved;
      }),
  };
}
