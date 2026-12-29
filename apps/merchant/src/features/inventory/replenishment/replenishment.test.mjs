import test from 'node:test';
import assert from 'node:assert/strict';
import { replenishmentEstimate } from './replenishment.ts';

const evidence = {
  historyDays: 3, consumed: '10', available: '5', confirmedTransfers: '4',
  incoming: '999', unit: 'unit',
};
test('advice rounds demand up and subtracts only saleable stock and confirmed transfers', () => {
  assert.deepEqual(replenishmentEstimate(evidence, '1', '3'),
    {kind:'estimate', demand:14n, suggested:5n});
  assert.deepEqual(replenishmentEstimate({...evidence, available:'100'}, '0', '1'),
    {kind:'estimate', demand:4n, suggested:0n});
});
test('advice withholds estimates without a complete day or valid inputs', () => {
  assert.deepEqual(replenishmentEstimate({...evidence,historyDays:0}, '1', '7'), {kind:'no-history'});
  for (const [lead,coverage] of [['','7'],['366','7'],['1','0'],['1','366']])
    assert.deepEqual(replenishmentEstimate(evidence,lead,coverage),{kind:'invalid'});
});
test('advice uses exact arithmetic for large stock quantities', () => {
  const result=replenishmentEstimate({...evidence,consumed:'999999999999999999999999999999',available:'0',confirmedTransfers:'0'},'365','365');
  assert.equal(result.demand,243333333333333333333333333333090n);
  assert.equal(result.suggested,result.demand);
});
