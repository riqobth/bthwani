import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';

registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const {supportResponsibilityOperations}=await import('./responsibility.ts');
const version='a'.repeat(64);
const evidence={
 commerce:{order:{id:7,storeId:8,status:'completed',method:null,source:null,revision:1},report:null,returns:[],returnsTruncated:false},
 fulfillment:{stage:null,captainId:null,events:[],eventsTruncated:false},
 commission:{source:'missing',agreementId:null},
};
const page={caseId:1,orderId:7,itemId:null,evidenceVersion:version,evidence,currentRevision:0,items:[],more:false};
const command={requestId:'11111111-1111-4111-8111-111111111111',expectedRevision:0,evidenceVersion:version,proposal:'unresolved',reason:'Review',referred:true};
const saved={id:3,caseId:1,revision:1,actorId:9,proposal:command.proposal,reason:command.reason,referred:true,evidenceVersion:version,evidence,createdAt:'2026-01-01T00:00:00Z'};
test('scopes review evidence and replays the exact submitted command',async()=>{
 let data=page,seen,calls=0;
 const operations=supportResponsibilityOperations({
  api:{GET:async(path,options)=>{calls++;seen={path,options};return {response:{ok:true},data}},
   POST:async(path,options)=>{calls++;seen={path,options};return {response:{ok:true},data}}},
  writeHeaders:s=>({'X-Session-Token':s.token}),bounded:run=>run(new AbortController().signal),
 });
 const session={token:'test'};
 assert.deepEqual(await operations.supportResponsibility(session,1),page);
 assert.equal(seen.path,'/operator/support/cases/{id}/responsibility');
 data={...page,evidence:{...evidence,commerce:{...evidence.commerce,order:{...evidence.commerce.order,id:99}}}};
 await assert.rejects(()=>operations.supportResponsibility(session,1));
 data={...page,evidence:{...evidence,fulfillment:{...evidence.fulfillment,handoffCode:'private'}}};
 await assert.rejects(()=>operations.supportResponsibility(session,1));
 data=saved;
 assert.deepEqual(await operations.recordSupportResponsibility(session,1,7,null,command),saved);
 assert.deepEqual(seen.options.body,command);
 assert.equal(seen.options.headers['X-Session-Token'],'test');
 data={...saved,revision:2};
 await assert.rejects(()=>operations.recordSupportResponsibility(session,1,7,null,command));
 const before=calls;
 await assert.rejects(()=>operations.recordSupportResponsibility(session,1,7,null,{...command,expectedRevision:-1}));
 await assert.rejects(()=>operations.recordSupportResponsibility(session,1,7,null,{...command,reason:' Review'}));
 assert.equal(calls,before);
 data={items:[{id:3,caseId:1,orderId:7,revision:1,proposal:'unresolved',createdAt:saved.createdAt}],more:false};
 assert.deepEqual(await operations.supportResponsibilityQueue(session),data);
 data={items:[{...data.items[0],reason:'private'}],more:false};
 await assert.rejects(()=>operations.supportResponsibilityQueue(session));
});
