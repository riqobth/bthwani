import type { ClientContext } from "../../client-context";
import type {CreateSharedOfferInput,SharedOfferReceipt,UpdateCatalogItemInput} from './contracts';
import type {Session} from '../identity/contracts';
import { ServiceError } from "../../service-error";
import { parseCatalogItem, parseCatalogItems, validateCatalogInput } from "./catalog-validation";
import { isNonNilUuid, nonnegativeMinor, record, storeId } from "../../validation/primitives";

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
    createSharedOffer: (s: Session, id: number, itemId: number, body: CreateSharedOfferInput) =>
      bounded(async (signal) => {
        if (
          !storeId(id) ||
          !storeId(itemId) ||
          !isNonNilUuid(body.requestId) ||
          !nonnegativeMinor(body.priceMinor) ||
          typeof body.currency !== "string" ||
          !/^[A-Z]{3}$/.test(body.currency) ||
          typeof body.sourceRevision !== "string" ||
          !/^[1-9][0-9]{0,18}$/.test(body.sourceRevision) ||
          typeof body.available !== "boolean"
        )
          throw new ServiceError(400);
        const r = await api.POST("/stores/{id}/items/{itemId}/shared-offers", {
          signal,
          headers: writeHeaders(s),
          params: { path: { id, itemId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const v: unknown = r.data;
        if (
          !record(v) ||
          Object.keys(v).length !== 8 ||
          v.storeId !== id ||
          v.sourceItemId !== itemId ||
          !storeId(v.itemId) ||
          v.itemId === itemId ||
          v.requestId !== body.requestId ||
          v.sourceRevision !== body.sourceRevision ||
          v.priceMinor !== body.priceMinor ||
          v.currency !== body.currency ||
          v.available !== body.available
        )
          throw new ServiceError(503);
        return v as unknown as SharedOfferReceipt;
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
          saved.title !== body.title ||
          saved.unit !== body.unit ||
          saved.priceMinor !== body.priceMinor ||
          saved.currency !== body.currency ||
          saved.stockQty !== body.stockQty ||
          saved.available !== body.available
        )
          throw new ServiceError(503);
        return saved;
      }),
  };
}
