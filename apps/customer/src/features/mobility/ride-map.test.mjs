import test from 'node:test';
import assert from 'node:assert/strict';

const { rideMapCameraCenter } = await import('./ride-map.ts');

test('ride map starts from a broad fallback without route coordinates', () => {
  const fallback = { latitude: 15.3694, longitude: 44.191 };
  assert.deepEqual(rideMapCameraCenter([], fallback), { coordinates: fallback, zoom: 12 });
});

test('ride map centers a single selected point for pin correction', () => {
  const point = { latitude: 15.37, longitude: 44.2 };
  assert.deepEqual(rideMapCameraCenter([point], { latitude: 0, longitude: 0 }), {
    coordinates: point,
    zoom: 14,
  });
});

test('ride map centers selected route points without changing their order or values', () => {
  const points = [
    { latitude: 15, longitude: 44 },
    { latitude: 16, longitude: 46 },
    { latitude: 14, longitude: 45 },
  ];
  const before = structuredClone(points);
  assert.deepEqual(rideMapCameraCenter(points, { latitude: 0, longitude: 0 }), {
    coordinates: { latitude: 15, longitude: 45 },
    zoom: 11,
  });
  assert.deepEqual(points, before);
});
