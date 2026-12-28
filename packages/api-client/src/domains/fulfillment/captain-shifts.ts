import type { ClientContext } from "../../client-context";
import type { components } from "../../generated/api.generated.ts";
import { ServiceError } from "../../service-error";
import { record, storeId } from "../../validation/primitives";
import type { Session } from "../identity/contracts";

export type CaptainShift = components["schemas"]["CaptainShift"];
export type CaptainShiftAction = "start" | "complete" | "cancel";

export interface ScheduleCaptainShiftInput {
  captainId: number;
  startsAt: string;
  endsAt: string;
  note?: string;
}

const shiftStates = new Set(["scheduled", "active", "completed", "cancelled"]);
const shiftActions = new Set<CaptainShiftAction>(["start", "complete", "cancel"]);

export function parseCaptainShift(value: unknown): CaptainShift {
  if (!record(value)) throw new ServiceError(503);
  if (
    !storeId(value.id) ||
    !storeId(value.captainId) ||
    typeof value.startsAt !== "string" ||
    typeof value.endsAt !== "string" ||
    typeof value.state !== "string" ||
    !shiftStates.has(value.state) ||
    (value.note !== null && typeof value.note !== "string") ||
    !storeId(value.createdBy) ||
    typeof value.revision !== "number" ||
    !Number.isInteger(value.revision) ||
    value.revision < 1 ||
    typeof value.createdAt !== "string" ||
    typeof value.updatedAt !== "string"
  ) {
    throw new ServiceError(503);
  }
  return value as CaptainShift;
}

export function captainShiftOperations(context: ClientContext) {
  const { api, headers, writeHeaders, bounded } = context;
  return {
    listCaptainShifts: (s: Session, captainId?: number, limit = 30) =>
      bounded(async (signal) => {
        if (
          (captainId !== undefined && !storeId(captainId)) ||
          !Number.isInteger(limit) ||
          limit < 1 ||
          limit > 100
        ) {
          throw new ServiceError(400);
        }
        const r = await api.GET("/operator/captains/shifts", {
          signal,
          headers: headers(s),
          params: { query: { captainId, limit } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseCaptainShift);
      }),
    scheduleCaptainShift: (s: Session, input: ScheduleCaptainShiftInput) =>
      bounded(async (signal) => {
        if (!storeId(input.captainId) || !input.startsAt || !input.endsAt) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/operator/captains/shifts", {
          signal,
          headers: writeHeaders(s),
          body: input,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseCaptainShift(r.data);
      }),
    listMyCaptainShifts: (s: Session, limit = 20) =>
      bounded(async (signal) => {
        if (!Number.isInteger(limit) || limit < 1 || limit > 100) {
          throw new ServiceError(400);
        }
        const r = await api.GET("/captain/shifts", {
          signal,
          headers: headers(s),
          params: { query: { limit } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseCaptainShift);
      }),
    transitionCaptainShift: (
      s: Session,
      shiftId: number,
      expectedRevision: number,
      action: CaptainShiftAction,
    ) =>
      bounded(async (signal) => {
        if (
          !storeId(shiftId) ||
          !Number.isInteger(expectedRevision) ||
          expectedRevision < 1 ||
          !shiftActions.has(action)
        ) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/captains/shifts/{shiftId}/transition", {
          signal,
          headers: writeHeaders(s),
          params: { path: { shiftId } },
          body: { expectedRevision, action },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseCaptainShift(r.data);
      }),
  };
}
