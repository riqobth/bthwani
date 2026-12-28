import type { ClientContext } from "../../client-context";
import type {OfferOrderCaptainInput,ReofferOrderAutomaticInput,StoreBthwaniCaptainCandidate} from './contracts';
import type {OrderRevisionReceipt} from '../commerce/contracts';
import type {Session} from '../identity/contracts';
import { ServiceError } from "../../service-error";
import { record, storeId } from "../../validation/primitives";

const vehicleTypes = new Set(["bicycle", "motorcycle", "car", "van"]);

function parseCandidate(value: unknown): StoreBthwaniCaptainCandidate {
  if (
    !record(value) ||
    !storeId(value.captainPersonId) ||
    typeof value.availableUntil !== "string" ||
    !Number.isFinite(Date.parse(value.availableUntil))
  ) {
    throw new ServiceError(503);
  }
  if (
    value.vehicleType !== undefined &&
    value.vehicleType !== null &&
    (typeof value.vehicleType !== "string" || !vehicleTypes.has(value.vehicleType))
  ) {
    throw new ServiceError(503);
  }
  return value as StoreBthwaniCaptainCandidate;
}

function parseRevisionReceipt(value: unknown): OrderRevisionReceipt {
  if (!record(value) || !storeId(value.revision)) {
    throw new ServiceError(503);
  }
  return value as OrderRevisionReceipt;
}

export function merchantCaptainSelectionOperations({ api, headers, bounded }: ClientContext) {
  return {
    listStoreBthwaniCandidates: (s: Session, id: number) =>
      bounded(async (signal) => {
        if (!storeId(id)) throw new ServiceError(400);
        const r = await api.GET("/stores/{id}/bthwani-candidates", {
          signal,
          headers: headers(s),
          params: { path: { id } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        const list = r.data.map(parseCandidate);
        if (new Set(list.map((c) => c.captainPersonId)).size !== list.length) {
          throw new ServiceError(503);
        }
        return list;
      }),
    offerOrderToBthwaniCaptain: (
      s: Session,
      id: number,
      orderId: number,
      body: OfferOrderCaptainInput,
    ) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(orderId) || !storeId(body.revision) || !storeId(body.captainPersonId)) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/stores/{id}/orders/{orderId}/offer-captain", {
          signal,
          headers: headers(s),
          params: { path: { id, orderId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseRevisionReceipt(r.data);
      }),
    reofferOrderAutomatic: (
      s: Session,
      id: number,
      orderId: number,
      body: ReofferOrderAutomaticInput,
    ) =>
      bounded(async (signal) => {
        if (!storeId(id) || !storeId(orderId) || !storeId(body.revision)) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/stores/{id}/orders/{orderId}/reoffer-automatic", {
          signal,
          headers: headers(s),
          params: { path: { id, orderId } },
          body,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseRevisionReceipt(r.data);
      }),
  };
}
