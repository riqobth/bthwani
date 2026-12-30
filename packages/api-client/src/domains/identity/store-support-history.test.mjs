import test from 'node:test';
import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
registerHooks({resolve(s,c,next){return next((s.startsWith('./')||s.startsWith('../'))&&!/\.(ts|mjs|js)$/.test(s)?s+'.ts':s,c)}});
const {storeSupportHistoryOperations}=await import('./store-support-history.ts');
const stamp='2026-12-30T10:00:00Z';
function fixture(data,status=200){
 const calls=[];
 const request=async(...args)=>{calls.push(args);return {data,response:{ok:status===200,status}}};
 return {calls,ops:storeSupportHistoryOperations({api:{GET:request,POST:request},writeHeaders:()=>({}),bounded:f=>f(undefined)})};
}
test('request receipt and read history validate scope and shape',async()=>{
 const r={caseId:2,storeId:4,supportPersonId:3,requestedAt:stamp};
 assert.deepEqual(await fixture(r).ops.requestStoreSupportAccess({},2),r);
 await assert.rejects(fixture({...r,caseId:8}).ops.requestStoreSupportAccess({},2),{status:503});
 const p={reads:[{id:1,caseId:2,supportPersonId:3,recordedAt:stamp}],nextId:null};
 const f=fixture(p);assert.deepEqual(await f.ops.storeSupportReadHistory({},4,5,6),p);
 assert.equal(f.calls[0][1].params.query.beforeId,6);
 await assert.rejects(fixture({...p,reads:[{...p.reads[0],id:0}]}).ops.storeSupportReadHistory({},4,5),{status:503});
 await assert.rejects(fixture(null,403).ops.storeSupportReadHistory({},4,5),{status:403});
});
