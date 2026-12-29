import test from 'node:test';
import assert from 'node:assert/strict';
import {validItemRemovalDecision} from './item-removal-command.ts';

test('only complete non-nil item removal decisions can be recovered',()=>{
 const value={requestId:'12345678-1234-4234-8234-123456789abc',
  proposalId:'22345678-1234-4234-8234-123456789abc',expectedRevision:'12',accept:true};
 assert.equal(validItemRemovalDecision(value),true);
 for(const invalid of [null,{}, {...value,accept:'true'}, {...value,expectedRevision:'0'},
  {...value,requestId:'00000000-0000-0000-0000-000000000000'}, {...value,extra:true}]){
  assert.equal(validItemRemovalDecision(invalid),false);
 }
});
