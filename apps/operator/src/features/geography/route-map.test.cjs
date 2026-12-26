const assert = require('node:assert/strict');
const { test } = require('node:test');
const { validMapPoint, mapLinks } = require('./route-map.ts');

test('map previews require complete finite coordinates within geographic bounds', () => {
  for (const [latitude, longitude] of [[null, 1], [1, undefined], [NaN, 0], [91, 0], [0, -181], [Infinity, 0]]) {
    assert.equal(validMapPoint({ latitude, longitude, label: 'test' }), false);
    assert.throws(() => mapLinks(latitude, longitude, 'test'), RangeError);
  }
  assert.equal(validMapPoint({ latitude: 0, longitude: 0, label: 'test' }), true);
  assert.equal(validMapPoint({ latitude: -90, longitude: 180, label: 'test' }), true);
});

test('links share only coordinates and the browser key for the embedded map', () => {
  const links = mapLinks(15.3, 44.2, 'test-key');
  const external = new URL(links.external), embed = new URL(links.embed);
  assert.equal(external.origin, 'https://www.google.com');
  assert.equal(external.pathname, '/maps/search/');
  assert.deepEqual([...external.searchParams.keys()].sort(), ['api', 'query']);
  assert.equal(external.searchParams.get('query'), '15.3,44.2');
  assert.equal(embed.pathname, '/maps/embed/v1/place');
  assert.deepEqual([...embed.searchParams.keys()].sort(), ['key', 'q', 'zoom']);
  assert.equal(embed.searchParams.get('q'), '15.3,44.2');
  assert.equal(embed.searchParams.get('key'), 'test-key');
  assert.equal(embed.searchParams.get('zoom'), '15');
});
