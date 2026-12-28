import type { ClientContext } from "../../client-context";
import type { components } from "../../generated/api.generated.ts";
import { ServiceError } from "../../service-error";
import { record, storeId } from "../../validation/primitives";
import type { Session } from "../identity/contracts";

export type CaptainFreshnessStatus =
  components["schemas"]["CaptainFreshnessStatus"];
export type StaleCaptainEvaluation =
  components["schemas"]["StaleCaptainEvaluation"];

export function validThresholdMinutes(value: number): boolean {
  return Number.isInteger(value) && value >= 1 && value <= 120;
}

export function parseCaptainFreshnessStatus(
  value: unknown,
): CaptainFreshnessStatus {
  if (!record(value)) throw new ServiceError(503);
  if (
    !storeId(value.captainId) ||
    typeof value.active !== "boolean" ||
    typeof value.available !== "boolean" ||
    (value.lastHeartbeatAt !== null && typeof value.lastHeartbeatAt !== "string") ||
    (value.ageMinutes !== null &&
      (typeof value.ageMinutes !== "number" ||
        !Number.isInteger(value.ageMinutes) ||
        value.ageMinutes < 0)) ||
    typeof value.thresholdMinutes !== "number" ||
    !validThresholdMinutes(value.thresholdMinutes) ||
    typeof value.isStale !== "boolean" ||
    typeof value.staleLocationExcluded !== "boolean" ||
    (value.staleLocationAlertedAt !== null &&
      typeof value.staleLocationAlertedAt !== "string")
  ) {
    throw new ServiceError(503);
  }
  return value as CaptainFreshnessStatus;
}

export function parseStaleCaptainEvaluation(
  value: unknown,
): StaleCaptainEvaluation {
  if (!record(value)) throw new ServiceError(503);
  if (
    typeof value.evaluatedAt !== "string" ||
    typeof value.thresholdMinutes !== "number" ||
    !validThresholdMinutes(value.thresholdMinutes) ||
    typeof value.newlyExcludedCount !== "number" ||
    !Number.isInteger(value.newlyExcludedCount) ||
    value.newlyExcludedCount < 0 ||
    typeof value.totalExcludedCount !== "number" ||
    !Number.isInteger(value.totalExcludedCount) ||
    value.totalExcludedCount < 0 ||
    !Array.isArray(value.captains)
  ) {
    throw new ServiceError(503);
  }
  value.captains.forEach(parseCaptainFreshnessStatus);
  return value as StaleCaptainEvaluation;
}

export function locationFreshnessOperations(context: ClientContext) {
  const { api, headers, writeHeaders, bounded } = context;
  return {
    getCaptainLocationFreshness: (s: Session, thresholdMinutes = 15) =>
      bounded(async (signal) => {
        if (!validThresholdMinutes(thresholdMinutes)) {
          throw new ServiceError(400);
        }
        const r = await api.GET("/captain/location-freshness", {
          signal,
          headers: headers(s),
          params: { query: { thresholdMinutes } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseCaptainFreshnessStatus(r.data);
      }),
    recordCaptainLocationHeartbeat: (
      s: Session,
      latitude: number,
      longitude: number,
    ) =>
      bounded(async (signal) => {
        if (
          !Number.isFinite(latitude) ||
          latitude < -90 ||
          latitude > 90 ||
          !Number.isFinite(longitude) ||
          longitude < -180 ||
          longitude > 180
        ) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/captain/location-heartbeat", {
          signal,
          headers: writeHeaders(s),
          body: { latitude, longitude },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseCaptainFreshnessStatus(r.data);
      }),
    listStaleCaptains: (s: Session, thresholdMinutes = 15) =>
      bounded(async (signal) => {
        if (!validThresholdMinutes(thresholdMinutes)) {
          throw new ServiceError(400);
        }
        const r = await api.GET("/operator/captains/stale-locations", {
          signal,
          headers: headers(s),
          params: { query: { thresholdMinutes } },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseCaptainFreshnessStatus);
      }),
    evaluateStaleCaptains: (s: Session, thresholdMinutes = 15) =>
      bounded(async (signal) => {
        if (!validThresholdMinutes(thresholdMinutes)) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/operator/captains/stale-locations/evaluate", {
          signal,
          headers: writeHeaders(s),
          body: { thresholdMinutes },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseStaleCaptainEvaluation(r.data);
      }),
  };
}
