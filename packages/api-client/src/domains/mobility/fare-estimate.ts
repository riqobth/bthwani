import type { ClientContext } from "../../client-context";
import type { components } from "../../generated/api.generated.ts";
import { ServiceError } from "../../service-error";
import { record } from "../../validation/primitives";
import type { Session } from "../identity/contracts";

export type RideFareEstimate = components["schemas"]["RideFareEstimate"];

export interface EstimateRideFareInput {
  pickupLatitude: number;
  pickupLongitude: number;
  dropoffLatitude: number;
  dropoffLongitude: number;
  intermediateLatitude?: number;
  intermediateLongitude?: number;
  vehicleClass?: "economy" | "comfort" | "motorcycle";
}

const vehicleClasses = new Set(["economy", "comfort", "motorcycle"]);

export function parseRideFareEstimate(value: unknown): RideFareEstimate {
  if (!record(value)) throw new ServiceError(503);
  if (
    typeof value.vehicleClass !== "string" ||
    !vehicleClasses.has(value.vehicleClass) ||
    typeof value.currency !== "string" ||
    !/^[A-Z]{3}$/.test(value.currency) ||
    typeof value.distanceKm !== "number" ||
    !Number.isFinite(value.distanceKm) ||
    value.distanceKm < 0 ||
    typeof value.baseFareMinor !== "number" ||
    !Number.isSafeInteger(value.baseFareMinor) ||
    value.baseFareMinor < 0 ||
    typeof value.perKmRateMinor !== "number" ||
    !Number.isSafeInteger(value.perKmRateMinor) ||
    value.perKmRateMinor < 0 ||
    typeof value.distanceFareMinor !== "number" ||
    !Number.isSafeInteger(value.distanceFareMinor) ||
    value.distanceFareMinor < 0 ||
    typeof value.minimumFareMinor !== "number" ||
    !Number.isSafeInteger(value.minimumFareMinor) ||
    value.minimumFareMinor < 0 ||
    typeof value.minimumApplied !== "boolean" ||
    typeof value.estimatedTotalMinor !== "number" ||
    !Number.isSafeInteger(value.estimatedTotalMinor) ||
    value.estimatedTotalMinor < 0 ||
    value.isEstimate !== true ||
    typeof value.basisSummary !== "string" ||
    typeof value.disclaimer !== "string"
  ) {
    throw new ServiceError(503);
  }
  return value as RideFareEstimate;
}

export function rideFareEstimateOperations(context: ClientContext) {
  const { api, writeHeaders, bounded } = context;
  return {
    estimateRideFare: (s: Session, input: EstimateRideFareInput) =>
      bounded(async (signal) => {
        if (
          !Number.isFinite(input.pickupLatitude) ||
          input.pickupLatitude < -90 ||
          input.pickupLatitude > 90 ||
          !Number.isFinite(input.pickupLongitude) ||
          input.pickupLongitude < -180 ||
          input.pickupLongitude > 180 ||
          !Number.isFinite(input.dropoffLatitude) ||
          input.dropoffLatitude < -90 ||
          input.dropoffLatitude > 90 ||
          !Number.isFinite(input.dropoffLongitude) ||
          input.dropoffLongitude < -180 ||
          input.dropoffLongitude > 180 ||
          ((input.intermediateLatitude === undefined) !== (input.intermediateLongitude === undefined)) ||
          (input.intermediateLatitude !== undefined && (!Number.isFinite(input.intermediateLatitude) || input.intermediateLatitude < -90 || input.intermediateLatitude > 90)) ||
          (input.intermediateLongitude !== undefined && (!Number.isFinite(input.intermediateLongitude) || input.intermediateLongitude < -180 || input.intermediateLongitude > 180)) ||
          (input.vehicleClass !== undefined &&
            !vehicleClasses.has(input.vehicleClass))
        ) {
          throw new ServiceError(400);
        }
        const r = await api.POST("/rides/fare-estimate", {
          signal,
          headers: writeHeaders(s),
          body: input,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseRideFareEstimate(r.data);
      }),
  };
}
