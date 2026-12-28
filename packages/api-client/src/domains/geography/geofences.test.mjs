import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import test from "node:test";

registerHooks({
  resolve(specifier, context, nextResolve) {
    if (
      (specifier.startsWith("./") || specifier.startsWith("../")) &&
      !specifier.endsWith(".ts") &&
      !specifier.endsWith(".mjs") &&
      !specifier.endsWith(".js")
    ) {
      return nextResolve(`${specifier}.ts`, context);
    }
    return nextResolve(specifier, context);
  },
});

const {
  validGeofenceInput,
  parseServiceAreaGeofence,
  parseDeliveryZoneResolution,
} = await import("./geofences.ts");

test("validGeofenceInput enforces circle and polygon rules", () => {
  assert.equal(
    validGeofenceInput({
      geometryKind: "circle",
      centerLat: 15.35,
      centerLng: 44.2,
      radiusMeters: 2500,
      baseFeeMinor: 500,
      currency: "YER",
    }),
    true,
  );
  assert.equal(
    validGeofenceInput({
      geometryKind: "circle",
      centerLat: 15.35,
      centerLng: 44.2,
      radiusMeters: 25,
      baseFeeMinor: 500,
      currency: "YER",
    }),
    false,
  );
  assert.equal(
    validGeofenceInput({
      geometryKind: "polygon",
      polygonPoints: [
        { lat: 12.77, lng: 45.02 },
        { lat: 12.77, lng: 45.05 },
        { lat: 12.79, lng: 45.04 },
      ],
      baseFeeMinor: 700,
      currency: "YER",
    }),
    true,
  );
  assert.equal(
    validGeofenceInput({
      geometryKind: "polygon",
      polygonPoints: [
        { lat: 12.77, lng: 45.02 },
        { lat: 12.77, lng: 45.02 },
        { lat: 12.79, lng: 45.04 },
      ],
      baseFeeMinor: 700,
      currency: "YER",
    }),
    false,
  );
});

test("parseServiceAreaGeofence and parseDeliveryZoneResolution validate shapes", () => {
  const gf = {
    serviceAreaId: 10,
    cityId: 1,
    cityName: "Sanaa",
    serviceAreaName: "Sabeen",
    geometryKind: "circle",
    centerLat: 15.35,
    centerLng: 44.2,
    radiusMeters: 2500,
    baseFeeMinor: 500,
    currency: "YER",
    revision: "1",
  };
  assert.deepEqual(parseServiceAreaGeofence(gf), gf);
  assert.throws(() => parseServiceAreaGeofence({ ...gf, currency: "ye" }));

  const resolution = {
    matched: true,
    latitude: 15.35,
    longitude: 44.2,
    zones: [
      {
        serviceAreaId: 10,
        cityId: 1,
        cityName: "Sanaa",
        serviceAreaName: "Sabeen",
        geometryKind: "circle",
        baseFeeMinor: 500,
        currency: "YER",
        revision: "1",
      },
    ],
  };
  assert.deepEqual(parseDeliveryZoneResolution(resolution), resolution);
  assert.throws(() =>
    parseDeliveryZoneResolution({ ...resolution, latitude: 100 }),
  );
});
