import type { ClientContext } from "../../client-context";
import type { components } from "../../generated/api.generated.ts";
import { ServiceError } from "../../service-error";
import { record, storeId } from "../../validation/primitives";
import type { Session } from "../identity/contracts";

export type OperatorPeakDispatchCandidate =
  components["schemas"]["OperatorPeakDispatchCandidate"];
export type OperatorPeakDispatchCandidates =
  components["schemas"]["OperatorPeakDispatchCandidates"];
export type OperatorPeakAssignInput =
  components["schemas"]["OperatorPeakAssignInput"];
export type OperatorPeakAssignResult =
  components["schemas"]["OperatorPeakAssignResult"];

const positiveRevision = (v: unknown): v is string =>
  typeof v === "string" && /^[1-9][0-9]*$/.test(v);

const allowedStages = new Set([
  "withdrawn",
  "offered",
  "expired",
  "assigned",
  "authorized",
  "picked_up",
  "delivered",
  "returned",
]);

const activeStages = new Set([
  "assigned",
  "authorized",
  "picked_up",
  "delivered",
]);

function hasControlChar(value: string): boolean {
  for (let i = 0; i < value.length; i += 1) {
    const code = value.charCodeAt(i);
    if (code <= 0x1f || code === 0x7f) return true;
  }
  return false;
}

export function validPeakAssignReason(raw: unknown): raw is string {
  if (typeof raw !== "string") return false;
  const trimmed = raw.trim();
  return trimmed.length >= 3 && trimmed.length <= 300 && !hasControlChar(trimmed);
}

export function parseOperatorPeakDispatchCandidates(
  value: unknown,
): OperatorPeakDispatchCandidates {
  if (!record(value)) throw new ServiceError(503);
  const {
    orderId,
    revision,
    deliverySource,
    deliveryStage,
    maxPeakActive,
    candidates,
  } = value;
  if (
    !storeId(orderId) ||
    !positiveRevision(revision) ||
    (deliverySource !== "bthwani" && deliverySource !== "store") ||
    (deliveryStage !== undefined &&
      deliveryStage !== null &&
      (typeof deliveryStage !== "string" ||
        !allowedStages.has(deliveryStage))) ||
    typeof maxPeakActive !== "number" ||
    !Number.isInteger(maxPeakActive) ||
    maxPeakActive < 1 ||
    maxPeakActive > 3 ||
    !Array.isArray(candidates)
  ) {
    throw new ServiceError(503);
  }
  for (const item of candidates) {
    if (
      !record(item) ||
      !storeId(item.captainId) ||
      typeof item.activeDeliveries !== "number" ||
      !Number.isInteger(item.activeDeliveries) ||
      item.activeDeliveries < 0 ||
      item.activeDeliveries > 3 ||
      typeof item.peakCap !== "number" ||
      !Number.isInteger(item.peakCap) ||
      item.peakCap < 1 ||
      item.peakCap > 3 ||
      typeof item.availableSeconds !== "number" ||
      !Number.isInteger(item.availableSeconds) ||
      item.availableSeconds < 0
    ) {
      throw new ServiceError(503);
    }
  }
  return value as OperatorPeakDispatchCandidates;
}

export function parseOperatorPeakAssignResult(
  value: unknown,
): OperatorPeakAssignResult {
  if (!record(value)) throw new ServiceError(503);
  const { orderId, revision, captainId, stage, peakOverride, activeDeliveries } =
    value;
  if (
    !storeId(orderId) ||
    !positiveRevision(revision) ||
    !storeId(captainId) ||
    typeof stage !== "string" ||
    !activeStages.has(stage) ||
    peakOverride !== true ||
    typeof activeDeliveries !== "number" ||
    !Number.isInteger(activeDeliveries) ||
    activeDeliveries < 1 ||
    activeDeliveries > 3
  ) {
    throw new ServiceError(503);
  }
  return value as OperatorPeakAssignResult;
}

export function operatorPeakDispatchOperations(context: ClientContext) {
  const { api, headers, writeHeaders, bounded } = context;
  return {
    operatorPeakDispatchCandidates: (s: Session, id: number) =>
      bounded(async (signal) => {
        if (!storeId(id)) throw new ServiceError(400);
        const r = await api.GET(
          "/operator/orders/{id}/peak-dispatch-candidates",
          {
            signal,
            headers: headers(s),
            params: { path: { id } },
          },
        );
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseOperatorPeakDispatchCandidates(r.data);
      }),
    operatorAssignPeakDelivery: (
      s: Session,
      id: number,
      input: OperatorPeakAssignInput,
    ) =>
      bounded(async (signal) => {
        if (
          !storeId(id) ||
          !storeId(input.captainId) ||
          !positiveRevision(input.revision) ||
          !validPeakAssignReason(input.reason)
        ) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/operator/orders/{id}/peak-assign", {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
          body: {
            captainId: input.captainId,
            revision: input.revision,
            reason: input.reason.trim(),
          },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseOperatorPeakAssignResult(r.data);
      }),
  };
}
