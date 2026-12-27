import assert from "node:assert/strict";
import test from "node:test";
import {
  changeTransportLocation,
  changeTransportArea,
  canSubmitTransportRequest,
  emptyTransportLocation,
  hasVerifiedTransportAreas,
  reconcileTransportLocations,
} from "./transport-locations.ts";

const pickup = { areaId: 1, address: "Pickup", accessNote: "Door", latitude: "15", longitude: "44" };
const dropoff = { areaId: 2, address: "Dropoff", accessNote: "Gate", latitude: "16", longitude: "45" };
const locations = { pickup, dropoff };
const areas = [{ serviceAreaId: 1 }, { serviceAreaId: 2 }];

test("an unavailable area list blocks submission without discarding a draft", () => {
  assert.equal(hasVerifiedTransportAreas(locations, []), false);
  assert.equal(hasVerifiedTransportAreas(locations, areas), true);
  assert.deepEqual(reconcileTransportLocations(locations, areas, false), locations);
});

test("an address or area change clears the old pin and access details", () => {
  assert.deepEqual(changeTransportLocation(pickup, 1, "New"), {
    ...emptyTransportLocation(1), address: "New",
  });
  assert.deepEqual(changeTransportLocation(pickup, 2, ""), emptyTransportLocation(2));
  assert.equal(changeTransportLocation(pickup, 1, "Pickup"), pickup);
});

test("a confirmed removal invalidates the affected area and retains its draft", () => {
  const result = reconcileTransportLocations(locations, [areas[0]], false);
  assert.equal(result.pickup, pickup);
  assert.deepEqual(result.dropoff, { ...dropoff, areaId: undefined });
  assert.equal(hasVerifiedTransportAreas(result, [areas[0]]), false);
});

test("initial areas are selected only when initialization is requested", () => {
  const empty = { pickup: emptyTransportLocation(), dropoff: emptyTransportLocation() };
  assert.deepEqual(reconcileTransportLocations(empty, areas, true), {
    pickup: emptyTransportLocation(1), dropoff: emptyTransportLocation(1),
  });
  assert.deepEqual(reconcileTransportLocations(empty, areas, false), empty);
});

test("changing an area retains the address and requires a new pin", () => {
  assert.deepEqual(changeTransportArea(pickup, 2), {
    ...pickup, areaId: 2, latitude: "", longitude: "",
  });
  assert.equal(changeTransportArea(pickup, 1), pickup);
});

test("an unresolved request can be replayed without a fresh area list", () => {
  assert.equal(canSubmitTransportRequest(false, locations, []), false);
  assert.equal(canSubmitTransportRequest(false, locations, areas), true);
  assert.equal(canSubmitTransportRequest(true, locations, []), true);
});
