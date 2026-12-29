import assert from 'node:assert/strict';
import test from 'node:test';
import {archiveSafetyEntry,inspectSafetyCommands,removeSafetyCommand,saveSafetyCommand,validSafetyReason} from './order-safety-checkpoint.ts';
function storage(){
 const m=new Map();return {get length(){return m.size},key:i=>[...m.keys()][i]??null,
  getItem:k=>m.get(k)??null,setItem:(k,v)=>m.set(k,v),removeItem:k=>m.delete(k)};
}
const scope='a'.repeat(64),other='b'.repeat(64);
const command={kind:'order',target:10,requestId:'00000000-0000-4000-8000-000000000001',reason:'مراجعة',expectedVersion:0,action:'hold'};
test('recovery is scoped, immutable and replayable',()=>{
 const s=storage();saveSafetyCommand(s,scope,command);saveSafetyCommand(s,scope,command);
 assert.deepEqual(inspectSafetyCommands(s,scope).commands,[command]);
 assert.deepEqual(inspectSafetyCommands(s,other).commands,[]);
 assert.throws(()=>saveSafetyCommand(s,scope,{...command,reason:'آخر'}));
 assert.throws(()=>removeSafetyCommand(s,scope,{...command,reason:'آخر'}));
 removeSafetyCommand(s,scope,command);assert.equal(s.length,0);
});
test('invalid entries can be archived without losing their original value',()=>{
 const s=storage(),k='bthwani.order-safety.v1.'+scope+'.order.10';s.setItem(k,'broken');
 const e=inspectSafetyCommands(s,scope).invalid[0];assert.equal(e.target,10);
 archiveSafetyEntry(s,scope,e);assert.equal(s.getItem(k),null);
 assert.deepEqual(JSON.parse(s.getItem(s.key(0))),{sourceKey:k,raw:'broken'});
 assert.equal(validSafetyReason('x\ny'),false);
});
