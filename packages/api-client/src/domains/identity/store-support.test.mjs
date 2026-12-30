import test from 'node:test';
import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
registerHooks({resolve(s,c,next){return next((s.startsWith('./')||s.startsWith('../'))&&!/\.(ts|mjs|js)$/.test(s)?s+'.ts':s,c)}});
const {storeSupportOperations,StoreSupportRequestError}=await import('./store-support.ts');
const key='11111111-1111-4111-8111-111111111111';
const grant={id:1,caseId:2,supportPersonId:3,ttlSeconds:300,reason:'Review',expiresAt:'2026-12-30T10:05:00Z',
 createdAt:'2026-12-30T10:00:00Z',revokedAt:null,revision:1,state:'active'};
function fixture(data,status=200,fenced=false){
 const calls=[];
 const request=async(...args)=>{calls.push(args);return {data,response:{ok:status===200,status,headers:new Headers(fenced?{'X-Store-Support-Request-Fenced':'true'}:{})}}};
 return {calls,ops:storeSupportOperations({api:{GET:request,POST:request},writeHeaders:()=>({}),bounded:f=>f(undefined)})};
}
test('case grants bind the selected case, person, duration and reason',async()=>{
 const input={caseId:2,supportPersonId:3,ttlSeconds:300,reason:'Review',requestId:key};
 const f=fixture(grant);assert.deepEqual(await f.ops.grantStoreSupportAccess({},4,input),grant);
 assert.equal(f.calls[0][0],'/stores/{id}/support-access');
 await assert.rejects(fixture({...grant,caseId:5}).ops.grantStoreSupportAccess({},4,input),{status:503});
 await assert.rejects(fixture(null,409,true).ops.grantStoreSupportAccess({},4,input),e=>e instanceof StoreSupportRequestError&&e.requestFenced);
 await assert.rejects(fixture(null,403).ops.grantStoreSupportAccess({},4,input),e=>e instanceof StoreSupportRequestError&&!e.requestFenced);
});
test('projection and pagination reject malformed responses',async()=>{
 const page={requests:[{requestId:6,caseId:2,orderId:5,supportPersonId:3,requestedAt:'2026-12-30T10:00:00Z'}],grants:[grant],nextRequestId:null,nextGrantId:null};
 assert.deepEqual(await fixture(page).ops.listStoreSupportAccess({},4),page);
 await assert.rejects(fixture({...page,requests:[{requestId:6,caseId:0,orderId:5,supportPersonId:3,requestedAt:0}]}).ops.listStoreSupportAccess({},4),{status:503});
 const projection={caseId:2,orderId:5,storeId:4,status:'completed',expiresAt:'2026-12-30T10:05:00Z',items:[{id:1,name:'Item',quantity:1,unit:'piece'}]};
 assert.deepEqual(await fixture(projection).ops.readStoreSupportAccess({},2),projection);
 await assert.rejects(fixture({...projection,caseId:3}).ops.readStoreSupportAccess({},2),{status:503});
 await assert.rejects(fixture({...projection,items:[{id:1,name:'Item',quantity:0,unit:'piece'}]}).ops.readStoreSupportAccess({},2),{status:503});
});
