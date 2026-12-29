import test from 'node:test';
import assert from 'node:assert/strict';
import {inspectSuspensionCommands,quarantineSuspensionEntry,readSuspensionCommands,saveSuspensionCommand,removeSuspensionCommand,validSuspensionCommand,validSuspensionReason} from './store-suspension-checkpoint.ts';

function storage() {
  const map = new Map();
  return {get length(){return map.size},key:i=>[...map.keys()][i]??null,
    getItem:k=>map.get(k)??null,setItem:(k,v)=>map.set(k,v),removeItem:k=>map.delete(k)};
}
const scope='a'.repeat(64), other='b'.repeat(64);
const command={storeId:1,requestId:'00000000-0000-4000-8000-000000000001',revision:'0',state:'suspended',reason:'مراجعة تشغيلية'};

test('commands survive reload and remain scoped to the account and store',()=>{
  const s=storage();saveSuspensionCommand(s,scope,command);
  assert.deepEqual(readSuspensionCommands(s,scope),[command]);
  assert.deepEqual(readSuspensionCommands(s,other),[]);
  saveSuspensionCommand(s,scope,command);
  assert.throws(()=>saveSuspensionCommand(s,scope,{...command,reason:'سبب آخر'}));
  assert.throws(()=>removeSuspensionCommand(s,scope,{...command,reason:'سبب آخر'}));
  removeSuspensionCommand(s,scope,command);
  assert.deepEqual(readSuspensionCommands(s,scope),[]);
});
test('invalid commands and inaccessible storage fail closed',()=>{
  for(const patch of [{storeId:0},{requestId:'bad'},{revision:'-1'},{state:'other'},{reason:''},{reason:' x '},{reason:'x\ny'},{reason:'x'.repeat(501)}])
    assert.equal(validSuspensionCommand({...command,...patch}),false);
  assert.throws(()=>saveSuspensionCommand(storage(),'unverified',command));
  assert.throws(()=>readSuspensionCommands({get length(){throw Error('blocked')}},scope));
  assert.equal(validSuspensionReason('سبب تشغيلي'),true);
  assert.equal(validSuspensionReason('x\u007fy'),false);
});
test('malformed saved data blocks writes and cannot cross account scopes',()=>{
  const s=storage();saveSuspensionCommand(s,scope,command);
  const key=s.key(0);s.setItem(key,'{}');
  assert.throws(()=>readSuspensionCommands(s,scope));
  assert.deepEqual(readSuspensionCommands(s,other),[]);
  assert.throws(()=>saveSuspensionCommand(s,scope,command));
});
test('quarantine preserves the exact invalid entry and valid pending commands',()=>{
  const s=storage();saveSuspensionCommand(s,scope,command);
  const invalidKey=`bthwani.store-suspension.v1.${scope}.2`;
  s.setItem(invalidKey,'{broken');
  const view=inspectSuspensionCommands(s,scope);
  assert.deepEqual(view.commands,[command]);
  assert.equal(view.invalid[0].storeId,2);
  assert.deepEqual(inspectSuspensionCommands(s,other),{commands:[],invalid:[]});
  quarantineSuspensionEntry(s,scope,view.invalid[0],'00000000-0000-4000-8000-000000000002');
  assert.equal(s.getItem(invalidKey),null);
  assert.deepEqual(readSuspensionCommands(s,scope),[command]);
  const archive=Array.from({length:s.length},(_,i)=>s.key(i)).find(k=>k.includes('quarantine'));
  assert.deepEqual(JSON.parse(s.getItem(archive)),{sourceKey:invalidKey,raw:'{broken'});
});
test('quarantine never removes changed entries or entries whose archive failed',()=>{
  const s=storage(),key=`bthwani.store-suspension.v1.${scope}.2`;
  s.setItem(key,'broken');
  const entry=inspectSuspensionCommands(s,scope).invalid[0],archiveId='00000000-0000-4000-8000-000000000003';
  const write=s.setItem;
  s.setItem=(k,v)=>{write(k,v);if(k.includes('quarantine'))write(key,'changed')};
  assert.throws(()=>quarantineSuspensionEntry(s,scope,entry,archiveId));
  assert.equal(s.getItem(key),'changed');
  const failing=storage();failing.setItem(key,'broken');
  failing.setItem=()=>{};
  assert.throws(()=>quarantineSuspensionEntry(failing,scope,entry,archiveId));
  assert.equal(failing.getItem(key),'broken');
  assert.throws(()=>quarantineSuspensionEntry(s,other,entry,archiveId));
});
