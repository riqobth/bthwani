import assert from 'node:assert/strict';
import test from 'node:test';
import {startRideOfferRefresh} from './ride-offer-refresh.ts';

const flush = async () => {
  await Promise.resolve();
  await Promise.resolve();
};

test('stops in background, ignores old reads and resumes without overlap', async (t) => {
  t.mock.timers.enable({apis: ['setTimeout']});
  const pending = [];
  const received = [];
  const refresh = startRideOfferRefresh(
    () => new Promise(resolve => pending.push(resolve)),
    value => received.push(value),
    () => assert.fail('unexpected failure'),
    true,
  );
  assert.equal(pending.length, 1);
  t.mock.timers.tick(30000);
  assert.equal(pending.length, 1);
  refresh.setActive(false);
  refresh.setActive(true);
  assert.equal(pending.length, 1);
  pending[0]('old');
  await flush();
  assert.deepEqual(received, []);
  t.mock.timers.tick(1);
  assert.equal(pending.length, 2);
  pending[1]('current');
  await flush();
  assert.deepEqual(received, ['current']);
  refresh.setActive(false);
  t.mock.timers.tick(30000);
  assert.equal(pending.length, 2);
  refresh.setActive(true);
  assert.equal(pending.length, 3);
  refresh.stop();
  pending[2]('stopped');
  await flush();
  assert.deepEqual(received, ['current']);
});

test('retries a failed foreground read after the interval', async (t) => {
  t.mock.timers.enable({apis: ['setTimeout']});
  let reads = 0, failures = 0;
  const refresh = startRideOfferRefresh(
    async () => { reads++; throw Error('unavailable'); },
    () => assert.fail('unexpected result'),
    () => { failures++; },
    false,
  );
  assert.equal(reads, 0);
  refresh.setActive(true);
  await flush();
  assert.equal(failures, 1);
  t.mock.timers.tick(10000);
  await flush();
  assert.equal(reads, 2);
  assert.equal(failures, 2);
  refresh.stop();
});
