import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../../../..');
const contract = JSON.parse(fs.readFileSync(path.join(root, 'backend/contracts/http/openapi.json'), 'utf8'));
const schemas = contract.components.schemas;

test('ride request carries at most one optional intermediate stop and exact readback returns it', () => {
  const request = schemas.RequestRideInput;
  const ride = schemas.Ride;
  assert.ok(request.properties.intermediateStop, 'request needs an optional stop object');
  assert.ok(!request.required.includes('intermediateStop'), 'two-point ride requests remain compatible');
  assert.ok(ride.properties.intermediateStop, 'authorized ride readback needs its accepted stop');
  assert.equal(request.properties.intermediateStop.$ref, '#/components/schemas/RideIntermediateStop');
  assert.equal(ride.properties.intermediateStop.$ref, '#/components/schemas/RideIntermediateStop');
  const stop = schemas.RideIntermediateStop;
  assert.deepEqual(stop.required, ['areaId', 'address', 'latitude', 'longitude']);
  assert.equal(stop.additionalProperties, false);
});
