import type { components } from "../../generated/api.generated.ts";
import type { ClientContext } from "../../client-context";
import {
  measurementUnit,
  validBaseAmount,
  validMeasurementKind,
  type MeasurementKind,
} from "../catalog/measured-quantity";
import { ServiceError } from "../../service-error";
import {
  isIsoDate,
  isNonNilUuid,
  record,
  storeId,
  validDraftText,
} from "../../validation/primitives";
import {
  parsePurchaseOrder,
  parsePurchaseOrders,
  parseStockReceipt,
} from "./stock-validation";
import { parsePurchaseReceiptHistory } from "./purchase-receipt-history-validation";
import { parsePurchaseLot } from "./inventory-purchases-validation";

type Schemas = components["schemas"];
export type MeasuredPurchaseCommand = Schemas["MeasuredPurchaseCommand"];
export type MeasuredPurchasePage = Schemas["MeasuredPurchasePage"];
export type MeasuredPurchaseResponse =
  Schemas["MeasuredPurchaseCommandResponse"];
export type MeasuredPurchaseView = MeasuredPurchasePage["view"];
const keys = (v: Record<string, unknown>, k: string[]) =>
  Object.keys(v).length === k.length && k.every((x) => Object.hasOwn(v, x));
const text = (v: unknown, n: number): v is string =>
  typeof v === "string" &&
  v.length > 0 &&
  Array.from(v).length <= n &&
  v.trim() === v &&
  validDraftText(v);
const epoch = (v: unknown) =>
  typeof v === "string" &&
  /^(0|[1-9][0-9]{0,18})$/.test(v) &&
  BigInt(v) <= 9223372036854775807n;
function fail(): never {
  throw new ServiceError(503);
}

export function validMeasuredPurchaseCommand(
  v: unknown,
): v is MeasuredPurchaseCommand {
  if (
    !record(v) ||
    Array.isArray(v) ||
    !validMeasurementKind(v.kind) ||
    !isNonNilUuid(v.requestId) ||
    !isNonNilUuid(v.stockId) ||
    !validBaseAmount(v.quantity)
  )
    return false;
  const common = ["action", "kind", "requestId", "stockId", "quantity"];
  switch (v.action) {
    case "create":
      return (
        keys(v, [...common, "supplierId", "supplier", "unitEpoch"]) &&
        isNonNilUuid(v.supplierId) &&
        text(v.supplier, 120) &&
        epoch(v.unitEpoch)
      );
    case "receive":
      return (
        keys(v, [...common, "orderId", "reference", "branchId"]) &&
        isNonNilUuid(v.orderId) &&
        text(v.reference, 120) &&
        (v.branchId === null || isNonNilUuid(v.branchId))
      );
    case "receive_lot":
      return (
        keys(v, [
          ...common,
          "orderId",
          "reference",
          "branchId",
          "lotCode",
          "expiresOn",
        ]) &&
        isNonNilUuid(v.orderId) &&
        text(v.reference, 120) &&
        (v.branchId === null || isNonNilUuid(v.branchId)) &&
        text(v.lotCode, 80) &&
        (v.expiresOn === null || isIsoDate(v.expiresOn))
      );
    case "cancel":
      return keys(v, [...common, "orderId"]) && isNonNilUuid(v.orderId);
    case "reject":
      return (
        keys(v, [...common, "orderId", "reference", "reason"]) &&
        isNonNilUuid(v.orderId) &&
        text(v.reference, 120) &&
        text(v.reason, 240)
      );
    default:
      return false;
  }
}

export function parseMeasuredPurchaseResponse(
  v: unknown,
  store: number,
  item: number,
  c: MeasuredPurchaseCommand,
): MeasuredPurchaseResponse {
  if (!record(v) || !keys(v, ["action", "receipt"]) || v.action !== c.action)
    fail();
  const unit = measurementUnit(c.kind);
  switch (c.action) {
    case "create": {
      const p = parsePurchaseOrder(v.receipt);
      if (
        p.requestId !== c.requestId ||
        p.storeId !== store ||
        p.itemId !== item ||
        p.stockId !== c.stockId ||
        p.supplierId !== c.supplierId ||
        p.supplier !== c.supplier ||
        p.quantity !== c.quantity ||
        p.unit !== unit
      )
        fail();
      break;
    }
    case "receive":
    case "receive_lot": {
      let raw = v.receipt;
      if (c.action === "receive_lot") {
        if (!record(raw) || !keys(raw, ["receipt", "lot"])) fail();
        const l = parsePurchaseLot(raw.lot, item);
        if (
          l.requestId !== c.requestId ||
          l.orderId !== c.orderId ||
          l.stockId !== c.stockId ||
          l.quantity !== c.quantity ||
          l.reference !== c.reference ||
          l.lotCode !== c.lotCode ||
          l.expiresOn !== c.expiresOn ||
          l.branchId !== c.branchId
        )
          fail();
        raw = raw.receipt;
      }
      const p = parseStockReceipt(raw);
      if (
        p.storeId !== store ||
        p.itemId !== item ||
        p.requestId !== c.requestId ||
        p.stockId !== c.stockId ||
        p.quantity !== c.quantity ||
        p.reference !== c.reference ||
        p.unit !== unit ||
        (p.branchId ?? null) !== c.branchId
      )
        fail();
      break;
    }
    case "cancel":
    case "reject": {
      const p = v.receipt;
      if (
        !record(p) ||
        p.requestId !== c.requestId ||
        p.orderId !== c.orderId ||
        p.stockId !== c.stockId ||
        typeof p.recordedAt !== "string" ||
        !Number.isFinite(Date.parse(p.recordedAt))
      )
        fail();
      if (c.action === "cancel") {
        if (
          !keys(p, [
            "requestId",
            "orderId",
            "stockId",
            "cancelled",
            "recordedAt",
          ]) ||
          p.cancelled !== c.quantity
        )
          fail();
      } else if (
        !keys(p, [
          "requestId",
          "orderId",
          "stockId",
          "quantity",
          "reference",
          "reason",
          "recordedAt",
        ]) ||
        p.quantity !== c.quantity ||
        p.reference !== c.reference ||
        p.reason !== c.reason
      )
        fail();
      break;
    }
  }
  return v as unknown as MeasuredPurchaseResponse;
}

export function parseMeasuredPurchasePage(
  v: unknown,
  store: number,
  item: number,
  kind: MeasurementKind,
  view: MeasuredPurchaseView,
  order?: string,
): MeasuredPurchasePage {
  if (
    !record(v) ||
    !keys(v, ["view", "records"]) ||
    v.view !== view ||
    !Array.isArray(v.records) ||
    v.records.length > 100
  )
    fail();
  const seen = new Set<string>();
  if (view === "orders") {
    for (const p of parsePurchaseOrders(v.records)) {
      if (
        p.storeId !== store ||
        p.itemId !== item ||
        p.unit !== measurementUnit(kind) ||
        !isNonNilUuid(p.supplierId) ||
        seen.has(p.id)
      )
        fail();
      seen.add(p.id);
    }
  } else if (view === "lots") {
    for (const row of v.records) {
      const p = parsePurchaseLot(row, item);
      if (seen.has(p.requestId)) fail();
      seen.add(p.requestId);
    }
  } else if (view === "receipts") {
    if (!order) fail();
    for (const p of parsePurchaseReceiptHistory(
      v.records,
      store,
      item,
      order,
    )) {
      if (p.unit !== measurementUnit(kind) || seen.has(p.requestId)) fail();
      seen.add(p.requestId);
    }
  } else {
    for (const p of v.records) {
      if (
        !record(p) ||
        !keys(p, [
          "requestId",
          "orderId",
          "stockId",
          "quantity",
          "reference",
          "reason",
          "recordedAt",
        ]) ||
        !isNonNilUuid(p.requestId) ||
        p.orderId !== order ||
        !isNonNilUuid(p.stockId) ||
        !validBaseAmount(p.quantity) ||
        !text(p.reference, 120) ||
        !text(p.reason, 240) ||
        typeof p.recordedAt !== "string" ||
        !Number.isFinite(Date.parse(p.recordedAt)) ||
        seen.has(p.requestId)
      )
        fail();
      seen.add(p.requestId);
    }
  }
  return v as unknown as MeasuredPurchasePage;
}

export function measuredPurchaseOperations({
  api,
  headers,
  writeHeaders,
  bounded,
}: ClientContext) {
  type Session = Parameters<typeof headers>[0];
  return {
    commandMeasuredPurchase: (
      s: Session,
      id: number,
      itemId: number,
      body: MeasuredPurchaseCommand,
    ) =>
      bounded(async (signal) => {
        if (
          !storeId(id) ||
          !storeId(itemId) ||
          !validMeasuredPurchaseCommand(body)
        )
          throw new ServiceError(400);
        const r = await api.POST(
          "/stores/{id}/variable-offers/{itemId}/purchase-commands",
          {
            signal,
            headers: writeHeaders(s),
            params: { path: { id, itemId } },
            body,
          },
        );
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseMeasuredPurchaseResponse(r.data, id, itemId, body);
      }),
    measuredPurchases: (
      s: Session,
      id: number,
      itemId: number,
      kind: MeasurementKind,
      view: MeasuredPurchaseView,
      orderId?: string,
      before?: string,
    ) =>
      bounded(async (signal) => {
        if (
          !storeId(id) ||
          !storeId(itemId) ||
          !validMeasurementKind(kind) ||
          !["orders", "lots", "rejections", "receipts"].includes(view) ||
          (view === "rejections" || view === "receipts") !==
            (orderId !== undefined) ||
          (orderId !== undefined && !isNonNilUuid(orderId)) ||
          (before !== undefined && !isNonNilUuid(before))
        )
          throw new ServiceError(400);
        const r = await api.GET(
          "/stores/{id}/variable-offers/{itemId}/purchases",
          {
            signal,
            cache: "no-store",
            headers: headers(s),
            params: {
              path: { id, itemId },
              query: {
                kind,
                view,
                ...(orderId ? { orderId } : {}),
                ...(before ? { before } : {}),
              },
            },
          },
        );
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseMeasuredPurchasePage(
          r.data,
          id,
          itemId,
          kind,
          view,
          orderId,
        );
      }),
  };
}
