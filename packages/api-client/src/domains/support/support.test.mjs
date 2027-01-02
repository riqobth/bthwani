import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';

registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const {supportOperations}=await import('./support.ts');
const item={id:1,orderId:7,latestMessageId:2,subject:'Help',state:'open',resolution:null,createdAt:'2026-01-01T00:00:00Z'};
test('scopes Customer and Operator lists and rejects cross-order responses',async()=>{
 let data={items:[item],more:false},seen;
 const operations=supportOperations({
  api:{GET:async(path,options)=>{seen={path,options};return {response:{ok:true},data}}},
  writeHeaders:s=>({'X-Session-Token':s.token}),bounded:run=>run(new AbortController().signal)
 });
 const session={token:'test'};
 for(const operator of [false,true]){
  assert.deepEqual(await operations.supportCases(session,operator,3,operator?'open':undefined,7),data);
  assert.equal(seen.path,operator?'/operator/support/cases':'/me/support/cases');
  assert.equal(seen.options.params.query.orderId,7);
  assert.equal(seen.options.params.query.before,3);
  assert.equal(seen.options.headers['X-Session-Token'],'test');
  data={items:[{...item,orderId:8}],more:false};
  await assert.rejects(()=>operations.supportCases(session,operator,3,undefined,7));
  data={items:[item],more:false};
 }
 await assert.rejects(()=>operations.supportCases(session,false,undefined,undefined,0));
 await assert.rejects(()=>operations.supportCases(session,false,undefined,'open',7));
});
test('scopes Captain cases and rejects Captain reports on customer routes',async()=>{
 const ride={...item,orderId:null,rideId:12,reporterRole:'captain'};
 let data={items:[ride],more:false};
 const operations=supportOperations({
  api:{GET:async()=>({response:{ok:true},data})},
  writeHeaders:()=>({}),bounded:run=>run(new AbortController().signal)
 });
 assert.deepEqual(await operations.captainRideSupportCases({},12),data);
 await assert.rejects(()=>operations.captainRideSupportCases({},13));
 await assert.rejects(()=>operations.supportCases({}));
 data={case:ride,items:[{id:2,role:'captain',body:'Help',createdAt:item.createdAt}],more:false};
 assert.equal((await operations.captainRideSupportCase({},1)).items[0].role,'captain');
 await assert.rejects(()=>operations.supportCase({},1));
});
test('validates Operator service scope and rejects mismatched case types',async()=>{
 const ride={...item,orderId:null,rideId:12};
 let data={items:[ride],more:false},seen;
 const operations=supportOperations({
  api:{GET:async(path,options)=>{seen={path,options};return {response:{ok:true},data}}},
  writeHeaders:()=>({}),bounded:run=>run(new AbortController().signal)
 });
 assert.deepEqual(await operations.supportCases({},true,3,'open',undefined,'rides'),data);
 assert.equal(seen.options.params.query.service,'rides');
 await assert.rejects(()=>operations.supportCases({},true,3,'open',undefined,'shopping'));
 await assert.rejects(()=>operations.supportCases({},false,undefined,undefined,undefined,'rides'));
 await assert.rejects(()=>operations.supportCases({},true,undefined,'all',7,'shopping'));
 data={items:[item],more:false};
 assert.deepEqual(await operations.supportCases({},true,undefined,'open',undefined,'shopping'),data);
});
