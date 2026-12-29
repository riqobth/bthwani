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
  geofenceOperations,
  validGeofenceInput,
  parseServiceAreaGeofence,
  parseDeliveryZoneResolution,
} = await import("./geofences.ts");

function publicFeeFixture(data, status = 200) {
  const calls = [];
  const signal = new AbortController().signal;
  const operations = geofenceOperations({
    api: {
      GET: async (path, options) => {
        calls.push({ path, options });
        return { data, response: { ok: status === 200, status } };
      },
    },
    bounded: (run) => run(signal),
  });
  return { operations, calls, signal };
}

test("public delivery base fee preserves unconfigured, zero and positive fees", async () => {
  for (const fee of [
    { serviceAreaId: 10, baseFeeMinor: null, currency: null, revision: null },
    { serviceAreaId: 10, baseFeeMinor: 0, currency: "YER", revision: "1" },
    { serviceAreaId: 10, baseFeeMinor: 500, currency: "YER", revision: "2" },
  ]) {
    const { operations, calls, signal } = publicFeeFixture(fee);
    assert.deepEqual(await operations.publicDeliveryBaseFee(10), fee);
    assert.deepEqual(calls, [
      {
        path: "/service-areas/{id}/delivery-base-fee",
        options: { signal, params: { path: { id: 10 } } },
      },
    ]);
  }
});

test("public delivery base fee rejects malformed or inconsistent responses", async () => {
  const fee = { serviceAreaId: 10, baseFeeMinor: 500, currency: "YER", revision: "1" };
  for (const data of [
    null,
    {},
    { ...fee, serviceAreaId: 11 },
    { ...fee, extra: true },
    { ...fee, baseFeeMinor: null },
    { ...fee, baseFeeMinor: null, currency: null },
    { ...fee, baseFeeMinor: -1 },
    { ...fee, baseFeeMinor: 1.5 },
    { ...fee, baseFeeMinor: Number.MAX_SAFE_INTEGER + 1 },
    { ...fee, currency: "yer" },
    { ...fee, currency: null },
    { ...fee, revision: null },
    { ...fee, revision: "0" },
    { ...fee, revision: 1 },
  ]) {
    await assert.rejects(publicFeeFixture(data).operations.publicDeliveryBaseFee(10), {
      status: 503,
    });
  }
});

test("public delivery base fee rejects invalid IDs and preserves HTTP errors", async () => {
  const { operations, calls } = publicFeeFixture(null);
  for (const id of [0, -1, 1.5, Number.MAX_SAFE_INTEGER + 1]) {
    await assert.rejects(operations.publicDeliveryBaseFee(id), { status: 400 });
  }
  assert.equal(calls.length, 0);
  for (const status of [404, 429, 503]) {
    await assert.rejects(publicFeeFixture(null, status).operations.publicDeliveryBaseFee(10), {
      status,
    });
  }
});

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
