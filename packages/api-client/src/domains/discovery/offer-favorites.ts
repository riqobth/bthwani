import type { ClientContext } from "../../client-context";
import type {Session} from '../identity/contracts';
import { ServiceError } from "../../service-error";
import { record, storeId, trimmedText } from "../../validation/primitives";

export type FavoriteOffer = { itemId: number; saved: boolean };
export type FavoriteOfferSummary = {
  itemId: number;
  storeId: number;
  title: string;
};
export type FavoriteOfferPage = {
  items: FavoriteOfferSummary[];
  more: boolean;
};

export function offerFavoriteOperations({
  api,
  writeHeaders,
  bounded,
}: ClientContext) {
  function id(value: number) {
    if (!storeId(value)) throw new ServiceError(400);
  }
  function state(value: unknown, target: number): FavoriteOffer {
    if (
      !record(value) ||
      Object.keys(value).length !== 2 ||
      value.itemId !== target ||
      typeof value.saved !== "boolean"
    )
      throw new ServiceError(503);
    return { itemId: target, saved: value.saved };
  }
  function page(
    s: Session,
    query: { before?: number; storeId?: number; offerIds?: string },
    selection?: ReadonlySet<number>,
  ) {
    return bounded(async (signal): Promise<FavoriteOfferPage> => {
      const r = await api.GET("/me/favorite-offers", {
        signal,
        headers: writeHeaders(s),
        params: { query },
      });
      if (!r.response.ok) throw new ServiceError(r.response.status);
      const v: unknown = r.data;
      if (
        !record(v) ||
        Object.keys(v).length !== 2 ||
        !Array.isArray(v.items) ||
        v.items.length > 50 ||
        typeof v.more !== "boolean" ||
        (v.more && v.items.length !== 50)
      )
        throw new ServiceError(503);
      const items = v.items.map((x: unknown): FavoriteOfferSummary => {
        if (
          !record(x) ||
          Object.keys(x).length !== 3 ||
          !storeId(x.itemId) ||
          !storeId(x.storeId)
        )
          throw new ServiceError(503);
        return {
          itemId: x.itemId,
          storeId: x.storeId,
          title: trimmedText(x.title, 120, 503),
        };
      });
      if (
        (selection && v.more) ||
        items.some(
          (x, i) =>
            (selection && !selection.has(x.itemId)) ||
            (query.before !== undefined && x.itemId >= query.before) ||
            (query.storeId !== undefined && x.storeId !== query.storeId) ||
            (i > 0 && (items[i - 1]?.itemId ?? 0) <= x.itemId),
        )
      )
        throw new ServiceError(503);
      return { items, more: v.more };
    });
  }
  return {
    favoriteOffers: (s: Session, before?: number, store?: number) => {
      if (before !== undefined) id(before);
      if (store !== undefined) id(store);
      return page(s, {
        ...(before === undefined ? {} : { before }),
        ...(store === undefined ? {} : { storeId: store }),
      });
    },
    favoriteOfferPageStatus: (s: Session, ids: readonly number[]) => {
      const selected = new Set(ids);
      if (
        ids.length < 1 ||
        ids.length > 50 ||
        selected.size !== ids.length ||
        ids.some((v) => !storeId(v))
      )
        throw new ServiceError(400);
      return page(s, { offerIds: ids.join(",") }, selected).then(
        (p) => new Set(p.items.map((x) => x.itemId)),
      );
    },
    setFavoriteOffer: (s: Session, target: number, saved: boolean) =>
      bounded(async (signal) => {
        id(target);
        const opts = {
          signal,
          headers: writeHeaders(s),
          params: { path: { id: target } },
        };
        const r = saved
          ? await api.PUT("/me/favorite-offers/{id}", opts)
          : await api.DELETE("/me/favorite-offers/{id}", opts);
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const result = state(r.data, target);
        if (result.saved !== saved) throw new ServiceError(503);
        return result;
      }),
    popularStoreOffers: (store: number) =>
      bounded(async (signal) => {
        id(store);
        const r = await api.GET("/public/stores/{id}/popular-offers", {
          signal,
          params: { path: { id: store } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const v: unknown = r.data;
        if (
          !Array.isArray(v) ||
          v.length > 50 ||
          v.some((x) => !storeId(x)) ||
          new Set(v).size !== v.length
        )
          throw new ServiceError(503);
        return v as number[];
      }),
  };
}
