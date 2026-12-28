import type { ClientContext } from "../../client-context";
import type { components } from "../../generated/api.generated.ts";
import { ServiceError } from "../../service-error";
import { record, storeId } from "../../validation/primitives";
import type { Session } from "../identity/contracts";

export type DraftOrderItem = components["schemas"]["DraftOrderItem"];
export type DraftOrder = components["schemas"]["DraftOrder"];
export type CreateDraftOrderInput =
  components["schemas"]["CreateDraftOrderInput"];
export type ConfirmDraftOrderInput =
  components["schemas"]["ConfirmDraftOrderInput"];
export type ConfirmDraftOrderResult =
  components["schemas"]["ConfirmDraftOrderResult"];

const uuidPattern =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const positiveRevision = (v: unknown): v is string =>
  typeof v === "string" && /^[1-9][0-9]*$/.test(v);
const draftStatuses = new Set(["open", "expired", "cancelled", "converted"]);
const currencyPattern = /^[A-Z]{3}$/;

export function parseDraftOrder(value: unknown): DraftOrder {
  if (!record(value)) throw new ServiceError(503);
  if (
    !storeId(value.id) ||
    !storeId(value.storeId) ||
    typeof value.storeName !== "string" ||
    typeof value.reviewToken !== "string" ||
    !uuidPattern.test(value.reviewToken) ||
    typeof value.reviewPath !== "string" ||
    typeof value.status !== "string" ||
    !draftStatuses.has(value.status) ||
    typeof value.currency !== "string" ||
    !currencyPattern.test(value.currency) ||
    typeof value.subtotalMinor !== "number" ||
    !Number.isSafeInteger(value.subtotalMinor) ||
    value.subtotalMinor < 0 ||
    !positiveRevision(value.revision) ||
    value.reservesStockOrFunds !== false ||
    !Array.isArray(value.items)
  ) {
    throw new ServiceError(503);
  }
  for (const item of value.items) {
    if (
      !record(item) ||
      !storeId(item.itemId) ||
      typeof item.title !== "string" ||
      typeof item.quantity !== "number" ||
      !Number.isInteger(item.quantity) ||
      item.quantity < 1 ||
      item.quantity > 99 ||
      typeof item.unitPriceMinor !== "number" ||
      !Number.isSafeInteger(item.unitPriceMinor) ||
      typeof item.lineTotalMinor !== "number" ||
      item.lineTotalMinor !== item.unitPriceMinor * item.quantity
    ) {
      throw new ServiceError(503);
    }
  }
  return value as DraftOrder;
}

export function parseConfirmDraftOrderResult(
  value: unknown,
): ConfirmDraftOrderResult {
  if (
    !record(value) ||
    !storeId(value.draftOrderId) ||
    !storeId(value.orderId) ||
    value.status !== "converted"
  ) {
    throw new ServiceError(503);
  }
  return value as ConfirmDraftOrderResult;
}

export function draftOrderOperations(context: ClientContext) {
  const { api, headers, writeHeaders, bounded } = context;
  return {
    listStoreDraftOrders: (s: Session, storeIdValue: number) =>
      bounded(async (signal) => {
        if (!storeId(storeIdValue)) throw new ServiceError(400);
        const r = await api.GET("/stores/{id}/draft-orders", {
          signal,
          headers: headers(s),
          params: { path: { id: storeIdValue } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseDraftOrder);
      }),
    createStoreDraftOrder: (
      s: Session,
      storeIdValue: number,
      input: CreateDraftOrderInput,
    ) =>
      bounded(async (signal) => {
        if (
          !storeId(storeIdValue) ||
          !Array.isArray(input.items) ||
          input.items.length < 1 ||
          input.items.length > 25
        ) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/stores/{id}/draft-orders", {
          signal,
          headers: writeHeaders(s),
          params: { path: { id: storeIdValue } },
          body: input,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseDraftOrder(r.data);
      }),
    cancelStoreDraftOrder: (
      s: Session,
      storeIdValue: number,
      draftId: number,
      revision: string,
    ) =>
      bounded(async (signal) => {
        if (!storeId(storeIdValue) || !storeId(draftId) || !positiveRevision(revision)) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/stores/{id}/draft-orders/{draftId}/cancel", {
          signal,
          headers: writeHeaders(s),
          params: { path: { id: storeIdValue, draftId } },
          body: { revision },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseDraftOrder(r.data);
      }),
    getDraftOrderByToken: (token: string) =>
      bounded(async (signal) => {
        if (!uuidPattern.test(token)) throw new ServiceError(400);
        const r = await api.GET("/draft-orders/{token}", {
          signal,
          params: { path: { token } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseDraftOrder(r.data);
      }),
    confirmDraftOrder: (
      s: Session,
      token: string,
      input: ConfirmDraftOrderInput,
    ) =>
      bounded(async (signal) => {
        if (!uuidPattern.test(token) || !uuidPattern.test(input.requestId)) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/draft-orders/{token}/confirm", {
          signal,
          headers: writeHeaders(s),
          params: { path: { token } },
          body: input,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseConfirmDraftOrderResult(r.data);
      }),
  };
}
