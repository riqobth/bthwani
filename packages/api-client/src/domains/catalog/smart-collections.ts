import type { ClientContext } from "../../client-context";
import type { components } from "../../generated/api.generated.ts";
import { ServiceError } from "../../service-error";
import type { PublicComplement } from "./offer-complements";
import { parseOffer } from "./catalog-validation";
import { parseVariableOffer } from "./measured-quantity";
import { record, storeId } from "../../validation/primitives";

type Schemas = components["schemas"];
export type SmartCollectionKey = Schemas["SmartCollectionKey"];
export type SmartCollectionDiscount = Schemas["SmartCollectionDiscount"];
export type SmartCollectionItem = Omit<Schemas["SmartCollectionItem"], "entry"> & { entry: PublicComplement };
export type SmartCollectionResponse = Omit<Schemas["SmartCollectionResponse"], "items"> & { items: SmartCollectionItem[] };

const collectionKeys = new Set<string>(["newest", "discounted"]);
const discountTypes = new Set<string>(["fixed_minor", "percent_bps"]);

export function parseSmartCollection(value: unknown): SmartCollectionResponse {
  if (!record(value)) throw new ServiceError(503);
  if (
    !storeId(value.storeId) ||
    typeof value.collectionKey !== "string" ||
    !collectionKeys.has(value.collectionKey) ||
    typeof value.titleAr !== "string" ||
    value.titleAr.length === 0 ||
    !Array.isArray(value.items)
  ) {
    throw new ServiceError(503);
  }
  if (value.items.length > 24) throw new ServiceError(503);
  const seen = new Set<number>();
  const items: SmartCollectionItem[] = [];
  for (const item of value.items) {
    if (!record(item) || !record(item.entry) || Object.keys(item.entry).length !== 2) throw new ServiceError(503);
    const entry = item.entry;
    let parsed: SmartCollectionItem["entry"];
    let id: number;
    if (entry.kind === "fixed") {
      const offer = parseOffer(entry.offer);
      if (offer.storeId !== value.storeId) throw new ServiceError(503);
      id = offer.id;
      parsed = { kind: "fixed", offer };
    } else if (entry.kind === "measured") {
      const offer = parseVariableOffer(entry.offer, value.storeId);
      id = offer.itemId;
      parsed = { kind: "measured", offer };
    } else throw new ServiceError(503);
    if (seen.has(id)) throw new ServiceError(503);
    seen.add(id);
    if (item.discount !== null) {
      const d = item.discount;
      if (
        !record(d) ||
        !storeId(d.campaignId) ||
        typeof d.campaignTitle !== "string" ||
        typeof d.code !== "string" ||
        typeof d.discountType !== "string" ||
        !discountTypes.has(d.discountType) ||
        typeof d.discountValue !== "number" ||
        !Number.isSafeInteger(d.discountValue) ||
        d.discountValue <= 0 ||
        typeof d.estimatedDiscountMinor !== "number" ||
        !Number.isSafeInteger(d.estimatedDiscountMinor) ||
        d.estimatedDiscountMinor <= 0 ||
        typeof d.estimatedPriceMinor !== "number" ||
        !Number.isSafeInteger(d.estimatedPriceMinor) ||
        d.estimatedPriceMinor < 0
      ) {
        throw new ServiceError(503);
      }
    }
    items.push({ entry: parsed, discount: item.discount as SmartCollectionDiscount | null });
  }
  return { storeId: value.storeId, collectionKey: value.collectionKey as SmartCollectionKey, titleAr: value.titleAr, items };
}

export function smartCollectionOperations({ api, bounded }: ClientContext) {
  return {
    getStoreSmartCollection: (
      id: number,
      collectionKey: SmartCollectionKey,
      limit?: number,
    ) =>
      bounded(async (signal) => {
        if (!storeId(id) || !collectionKeys.has(collectionKey)) {
          throw new ServiceError(400);
        }
        if (
          limit !== undefined &&
          (!Number.isInteger(limit) || limit < 1 || limit > 24)
        ) {
          throw new ServiceError(400);
        }
        const r = await api.GET("/stores/{id}/smart-collections/{collectionKey}", {
          signal,
          params: {
            path: { id, collectionKey },
            query: limit === undefined ? {} : { limit },
          },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseSmartCollection(r.data);
      }),
  };
}
