import type { ClientContext } from "../../client-context";
import type { components } from "../../generated/api.generated.ts";
import { ServiceError } from "../../service-error";
import { record, storeId } from "../../validation/primitives";
import type { Session } from "../identity/contracts";

export type DispatchRadiusCandidate =
  components["schemas"]["DispatchRadiusCandidate"];
export type DispatchRadiusState =
  components["schemas"]["DispatchRadiusState"];

export interface ExpandDispatchRadiusInput {
  originLatitude: number;
  originLongitude: number;
  baseRadiusMeters?: number;
  stepMeters?: number;
  maxRadiusMeters?: number;
}

export function parseDispatchRadiusCandidate(
  value: unknown,
): DispatchRadiusCandidate {
  if (!record(value)) throw new ServiceError(503);
  if (
    !storeId(value.captainId) ||
    typeof value.distanceMeters !== "number" ||
    !Number.isInteger(value.distanceMeters) ||
    value.distanceMeters < 0
  ) {
    throw new ServiceError(503);
  }
  return value as DispatchRadiusCandidate;
}

export function parseDispatchRadiusState(value: unknown): DispatchRadiusState {
  if (!record(value)) throw new ServiceError(503);
  if (
    !storeId(value.orderId) ||
    typeof value.baseRadiusMeters !== "number" ||
    !Number.isInteger(value.baseRadiusMeters) ||
    typeof value.stepMeters !== "number" ||
    !Number.isInteger(value.stepMeters) ||
    typeof value.maxRadiusMeters !== "number" ||
    !Number.isInteger(value.maxRadiusMeters) ||
    typeof value.expansionStep !== "number" ||
    !Number.isInteger(value.expansionStep) ||
    value.expansionStep < 0 ||
    typeof value.currentRadiusMeters !== "number" ||
    !Number.isInteger(value.currentRadiusMeters) ||
    typeof value.atMaxRadius !== "boolean" ||
    typeof value.lastExpandedAt !== "string" ||
    typeof value.revision !== "number" ||
    !Number.isInteger(value.revision) ||
    value.revision < 1 ||
    typeof value.matchedCaptainCount !== "number" ||
    !Number.isInteger(value.matchedCaptainCount) ||
    value.matchedCaptainCount < 0 ||
    !Array.isArray(value.candidates)
  ) {
    throw new ServiceError(503);
  }
  value.candidates.forEach(parseDispatchRadiusCandidate);
  return value as DispatchRadiusState;
}

export function dispatchRadiusOperations(context: ClientContext) {
  const { api, headers, writeHeaders, bounded } = context;
  return {
    getOrderDispatchRadius: (s: Session, id: number) =>
      bounded(async (signal) => {
        if (!storeId(id)) throw new ServiceError(400);
        const r = await api.GET("/operator/orders/{id}/dispatch-radius", {
          signal,
          headers: headers(s),
          params: { path: { id } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseDispatchRadiusState(r.data);
      }),
    expandOrderDispatchRadius: (
      s: Session,
      id: number,
      input: ExpandDispatchRadiusInput,
    ) =>
      bounded(async (signal) => {
        if (
          !storeId(id) ||
          !Number.isFinite(input.originLatitude) ||
          input.originLatitude < -90 ||
          input.originLatitude > 90 ||
          !Number.isFinite(input.originLongitude) ||
          input.originLongitude < -180 ||
          input.originLongitude > 180
        ) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/operator/orders/{id}/dispatch-radius/expand", {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
          body: input,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseDispatchRadiusState(r.data);
      }),
  };
}
