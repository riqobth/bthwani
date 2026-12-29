import type { ClientContext } from "../../client-context";
import type { components } from "../../generated/api.generated.ts";
import { ServiceError } from "../../service-error";
import { record, storeId } from "../../validation/primitives";
import type { Session } from "../identity/contracts";

export type PublicDeliveryBaseFee = components["schemas"]["PublicDeliveryBaseFee"];
export type GeoPoint = components["schemas"]["GeoPoint"];
export type ServiceAreaGeofence =
  components["schemas"]["ServiceAreaGeofence"];
export type SetServiceAreaGeofenceInput =
  components["schemas"]["SetServiceAreaGeofenceInput"];
export type ResolvedDeliveryZone =
  components["schemas"]["ResolvedDeliveryZone"];
export type DeliveryZoneResolution =
  components["schemas"]["DeliveryZoneResolution"];

const currencyPattern = /^[A-Z]{3}$/;
const positiveRevision = (v: unknown): v is string =>
  typeof v === "string" && /^[1-9][0-9]*$/.test(v);

export function validGeoPoint(value: unknown): value is GeoPoint {
  return (
    record(value) &&
    Object.keys(value).length === 2 &&
    typeof value.lat === "number" &&
    typeof value.lng === "number" &&
    Number.isFinite(value.lat) &&
    Number.isFinite(value.lng) &&
    value.lat >= -90 &&
    value.lat <= 90 &&
    value.lng >= -180 &&
    value.lng <= 180
  );
}

export function validGeofenceInput(
  input: SetServiceAreaGeofenceInput,
): boolean {
  if (
    !record(input) ||
    !Number.isSafeInteger(input.baseFeeMinor) ||
    input.baseFeeMinor < 0 ||
    !currencyPattern.test(input.currency) ||
    (input.expectedRevision !== undefined &&
      !positiveRevision(input.expectedRevision))
  ) {
    return false;
  }
  if (input.geometryKind === "circle") {
    return (
      input.polygonPoints === undefined &&
      typeof input.centerLat === "number" &&
      typeof input.centerLng === "number" &&
      validGeoPoint({ lat: input.centerLat, lng: input.centerLng }) &&
      typeof input.radiusMeters === "number" &&
      Number.isInteger(input.radiusMeters) &&
      input.radiusMeters >= 50 &&
      input.radiusMeters <= 100000
    );
  }
  if (input.geometryKind === "polygon") {
    if (
      input.centerLat !== undefined ||
      input.centerLng !== undefined ||
      input.radiusMeters !== undefined ||
      !Array.isArray(input.polygonPoints) ||
      input.polygonPoints.length < 3 ||
      input.polygonPoints.length > 64 ||
      !input.polygonPoints.every(validGeoPoint)
    ) {
      return false;
    }
    const distinct = new Set(
      input.polygonPoints.map((pt) => `${pt.lat},${pt.lng}`),
    );
    return distinct.size >= 3;
  }
  return false;
}

export function parseServiceAreaGeofence(value: unknown): ServiceAreaGeofence {
  if (!record(value)) throw new ServiceError(503);
  const {
    serviceAreaId,
    cityId,
    cityName,
    serviceAreaName,
    geometryKind,
    baseFeeMinor,
    currency,
    revision,
  } = value;
  if (
    !storeId(serviceAreaId) ||
    !storeId(cityId) ||
    typeof cityName !== "string" ||
    cityName.length === 0 ||
    typeof serviceAreaName !== "string" ||
    serviceAreaName.length === 0 ||
    (geometryKind !== "circle" && geometryKind !== "polygon") ||
    typeof baseFeeMinor !== "number" ||
    !Number.isSafeInteger(baseFeeMinor) ||
    baseFeeMinor < 0 ||
    typeof currency !== "string" ||
    !currencyPattern.test(currency) ||
    !positiveRevision(revision)
  ) {
    throw new ServiceError(503);
  }
  return value as ServiceAreaGeofence;
}

export function parseDeliveryZoneResolution(
  value: unknown,
): DeliveryZoneResolution {
  if (!record(value)) throw new ServiceError(503);
  const { matched, latitude, longitude, zones } = value;
  if (
    typeof matched !== "boolean" ||
    !validGeoPoint({ lat: latitude, lng: longitude }) ||
    !Array.isArray(zones)
  ) {
    throw new ServiceError(503);
  }
  for (const zone of zones) {
    if (
      !record(zone) ||
      !storeId(zone.serviceAreaId) ||
      !storeId(zone.cityId) ||
      typeof zone.cityName !== "string" ||
      typeof zone.serviceAreaName !== "string" ||
      (zone.geometryKind !== "circle" && zone.geometryKind !== "polygon") ||
      typeof zone.baseFeeMinor !== "number" ||
      !Number.isSafeInteger(zone.baseFeeMinor) ||
      zone.baseFeeMinor < 0 ||
      typeof zone.currency !== "string" ||
      !currencyPattern.test(zone.currency) ||
      !positiveRevision(zone.revision)
    ) {
      throw new ServiceError(503);
    }
  }
  return value as DeliveryZoneResolution;
}

export function geofenceOperations(context: ClientContext) {
  const { api, headers, writeHeaders, bounded } = context;
  return {
    publicDeliveryBaseFee: (id: number) =>
      bounded(async signal => {
        if (!storeId(id)) throw new ServiceError(400);
        const r = await api.GET("/service-areas/{id}/delivery-base-fee", {signal, params: {path: {id}}});
        if (!r.response.ok) throw new ServiceError(r.response.status);
        const v = r.data;
        if (!record(v) || Object.keys(v).length !== 4 || v.serviceAreaId !== id ||
          (v.baseFeeMinor === null
            ? v.currency !== null || v.revision !== null
            : typeof v.baseFeeMinor !== "number" || !Number.isSafeInteger(v.baseFeeMinor) || v.baseFeeMinor < 0 ||
              typeof v.currency !== "string" || !currencyPattern.test(v.currency) || !positiveRevision(v.revision)))
          throw new ServiceError(503);
        return v as PublicDeliveryBaseFee;
      }),
    listServiceAreaGeofences: (s: Session) =>
      bounded(async (signal) => {
        const r = await api.GET("/operator/service-areas/geofences", {
          signal,
          headers: headers(s),
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        if (!Array.isArray(r.data)) throw new ServiceError(503);
        return r.data.map(parseServiceAreaGeofence);
      }),
    setServiceAreaGeofence: (
      s: Session,
      id: number,
      input: SetServiceAreaGeofenceInput,
    ) =>
      bounded(async (signal) => {
        if (!storeId(id) || !validGeofenceInput(input)) {
          throw new ServiceError(400);
        }
        const r = await api.PUT("/operator/service-areas/{id}/geofence", {
          signal,
          headers: writeHeaders(s),
          params: { path: { id } },
          body: input,
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseServiceAreaGeofence(r.data);
      }),
    resolveDeliveryZone: (lat: number, lng: number, cityId?: number) =>
      bounded(async (signal) => {
        if (
          !validGeoPoint({ lat, lng }) ||
          (cityId !== undefined && !storeId(cityId))
        ) {
          throw new ServiceError(400);
        }
        const r = await api.GET("/service-areas/resolve-zone", {
          signal,
          params: {
            query: {
              lat,
              lng,
              ...(cityId !== undefined ? { cityId } : {}),
            },
          },
        });
        if (!r.response.ok) throw new ServiceError(r.response.status);
        return parseDeliveryZoneResolution(r.data);
      }),
  };
}
