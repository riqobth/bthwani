import type { ClientContext } from "../../client-context";
import type { components } from "../../generated/api.generated";
import { ServiceError } from "../../service-error";
import {
  isNonNilUuid,
  isTimestamp,
  record,
  storeId,
  trimmedText,
} from "../../validation/primitives";
import type { Session } from "../identity/contracts";

export type StockShipmentDiscrepancyKind =
  components["schemas"]["StockShipmentDiscrepancyKind"];
export type StockShipmentDiscrepancyStatus =
  components["schemas"]["StockShipmentDiscrepancyStatus"];
export type StockShipmentDiscrepancy =
  components["schemas"]["StockShipmentDiscrepancy"];
export type ReportStockShipmentDiscrepancyInput =
  components["schemas"]["ReportStockShipmentDiscrepancyInput"];
export type ReviewStockShipmentDiscrepancyInput =
  components["schemas"]["ReviewStockShipmentDiscrepancyInput"];

const KINDS = new Set<string>(["short", "damaged", "over"]);
const STATUSES = new Set<string>(["pending_review", "approved", "rejected"]);
const DECISIONS = new Set<string>(["approve", "reject"]);

function positiveDecimal(value: unknown): value is string {
  return typeof value === "string" && /^[1-9][0-9]*$/.test(value);
}

function validQuantity(value: unknown): value is number {
  return (
    typeof value === "number" &&
    Number.isInteger(value) &&
    value >= 1 &&
    value <= 2147483647
  );
}

export function validReportShipmentDiscrepancyInput(
  value: unknown,
): value is ReportStockShipmentDiscrepancyInput {
  if (!record(value)) return false;
  if (!isNonNilUuid(value.requestId)) return false;
  if (typeof value.kind !== "string" || !KINDS.has(value.kind)) return false;
  if (!validQuantity(value.quantity)) return false;
  if (typeof value.reason !== "string") return false;
  try {
    const trimmed = trimmedText(value.reason, 240, 400);
    if (trimmed !== value.reason) return false;
  } catch {
    return false;
  }
  const hasLot = value.lotId !== undefined;
  const hasUntracked = value.untracked !== undefined;
  if (hasLot && !isNonNilUuid(value.lotId)) return false;
  if (hasUntracked && typeof value.untracked !== "boolean") return false;
  if (hasLot && value.untracked === true) return false;
  if (value.kind === "over" && (hasLot || value.untracked === true)) return false;
  return true;
}

export function validReviewShipmentDiscrepancyInput(
  value: unknown,
): value is ReviewStockShipmentDiscrepancyInput {
  if (!record(value)) return false;
  if (!isNonNilUuid(value.requestId)) return false;
  if (typeof value.decision !== "string" || !DECISIONS.has(value.decision))
    return false;
  if (typeof value.reviewNote !== "string") return false;
  try {
    const trimmed = trimmedText(value.reviewNote, 240, 400);
    if (trimmed !== value.reviewNote) return false;
  } catch {
    return false;
  }
  return true;
}

export function parseStockShipmentDiscrepancy(
  value: unknown,
  store: number,
  item: number,
  shipmentId: string,
): StockShipmentDiscrepancy {
  if (
    !record(value) ||
    !isNonNilUuid(value.id) ||
    value.shipmentId !== shipmentId ||
    value.storeId !== store ||
    value.itemId !== item ||
    typeof value.kind !== "string" ||
    !KINDS.has(value.kind) ||
    !validQuantity(value.quantity) ||
    typeof value.status !== "string" ||
    !STATUSES.has(value.status) ||
    !positiveDecimal(value.reportedBy) ||
    !isTimestamp(value.reportedAt)
  ) {
    throw new ServiceError(503);
  }
  const reason = trimmedText(value.reason, 240, 503);
  if (reason !== value.reason) throw new ServiceError(503);
  if (value.lotId !== undefined && !isNonNilUuid(value.lotId))
    throw new ServiceError(503);
  if (value.untracked !== undefined && value.untracked !== true)
    throw new ServiceError(503);
  if (value.lotId !== undefined && value.untracked === true)
    throw new ServiceError(503);
  if (
    value.kind === "over" &&
    (value.lotId !== undefined || value.untracked === true)
  )
    throw new ServiceError(503);
  if (value.status === "pending_review") {
    if (
      value.reviewedBy !== undefined ||
      value.reviewedAt !== undefined ||
      value.reviewNote !== undefined ||
      value.shipmentEventId !== undefined ||
      value.movementId !== undefined
    ) {
      throw new ServiceError(503);
    }
  } else {
    if (
      !positiveDecimal(value.reviewedBy) ||
      !isTimestamp(value.reviewedAt) ||
      typeof value.reviewNote !== "string"
    ) {
      throw new ServiceError(503);
    }
    const reviewNote = trimmedText(value.reviewNote, 240, 503);
    if (reviewNote !== value.reviewNote) throw new ServiceError(503);
    if (
      value.shipmentEventId !== undefined &&
      !isNonNilUuid(value.shipmentEventId)
    )
      throw new ServiceError(503);
    if (value.movementId !== undefined && !positiveDecimal(value.movementId))
      throw new ServiceError(503);
  }
  return value as unknown as StockShipmentDiscrepancy;
}

export function parseStockShipmentDiscrepancies(
  value: unknown,
  store: number,
  item: number,
  shipmentId: string,
): StockShipmentDiscrepancy[] {
  if (!Array.isArray(value) || value.length > 100) throw new ServiceError(503);
  return value.map((row) =>
    parseStockShipmentDiscrepancy(row, store, item, shipmentId),
  );
}

export function shipmentDiscrepancyOperations({
  api,
  headers,
  writeHeaders,
  bounded,
}: ClientContext) {
  return {
    listStockShipmentDiscrepancies: (
      s: Session,
      store: number,
      item: number,
      shipmentId: string,
      before?: string,
    ) =>
      bounded(async (signal) => {
        if (
          !storeId(store) ||
          !storeId(item) ||
          !isNonNilUuid(shipmentId) ||
          (before !== undefined && !isNonNilUuid(before))
        ) {
          throw new ServiceError(400);
        }
        const r = await api.GET(
          "/stores/{id}/items/{itemId}/stock/shipments/{shipmentId}/discrepancies",
          {
            signal,
            cache: "no-store",
            headers: headers(s),
            params: {
              path: { id: store, itemId: item, shipmentId },
              query: { before },
            },
          },
        );
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseStockShipmentDiscrepancies(r.data, store, item, shipmentId);
      }),
    reportStockShipmentDiscrepancy: (
      s: Session,
      store: number,
      item: number,
      shipmentId: string,
      body: ReportStockShipmentDiscrepancyInput,
    ) =>
      bounded(async (signal) => {
        if (
          !storeId(store) ||
          !storeId(item) ||
          !isNonNilUuid(shipmentId) ||
          !validReportShipmentDiscrepancyInput(body)
        ) {
          throw new ServiceError(400);
        }
        const r = await api.POST(
          "/stores/{id}/items/{itemId}/stock/shipments/{shipmentId}/discrepancies",
          {
            signal,
            headers: writeHeaders(s),
            params: { path: { id: store, itemId: item, shipmentId } },
            body,
          },
        );
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const out = parseStockShipmentDiscrepancy(
          r.data,
          store,
          item,
          shipmentId,
        );
        if (out.id !== body.requestId) throw new ServiceError(503);
        return out;
      }),
    reviewStockShipmentDiscrepancy: (
      s: Session,
      store: number,
      item: number,
      shipmentId: string,
      discrepancyId: string,
      body: ReviewStockShipmentDiscrepancyInput,
    ) =>
      bounded(async (signal) => {
        if (
          !storeId(store) ||
          !storeId(item) ||
          !isNonNilUuid(shipmentId) ||
          !isNonNilUuid(discrepancyId) ||
          !validReviewShipmentDiscrepancyInput(body)
        ) {
          throw new ServiceError(400);
        }
        const r = await api.POST(
          "/stores/{id}/items/{itemId}/stock/shipments/{shipmentId}/discrepancies/{discrepancyId}/review",
          {
            signal,
            headers: writeHeaders(s),
            params: {
              path: { id: store, itemId: item, shipmentId, discrepancyId },
            },
            body,
          },
        );
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const out = parseStockShipmentDiscrepancy(
          r.data,
          store,
          item,
          shipmentId,
        );
        if (out.id !== discrepancyId) throw new ServiceError(503);
        return out;
      }),
  };
}
