import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(e){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(specifier+'.ts',context);
  throw e;
 }
}});
const {platformOfferOperations}=await import('./platform-offer.ts');
const {createClientContext}=await import('../../client-context.ts');
const session={mode:'native',token:'test-token'};
const version='00000000-0000-4000-8000-000000000001';
const input={requestId:version,code:'PLAT10',title:'Offer',discountType:'fixed_minor',discountValue:10,
 currency:'USD',minSubtotalMinor:0,budgetMinor:100,startsAt:'2026-01-01T00:00:00Z',endsAt:'2027-01-01T00:00:00Z'};
const row={versionId:version,code:input.code,title:input.title,discountType:input.discountType,
 discountValue:10,currency:'USD',minSubtotalMinor:0,budgetMinor:100,spentMinor:10,
 startsAt:input.startsAt,endsAt:input.endsAt,state:'consented'};
const state={storeId:10,versions:[row]};
function fixture(data,status=200){
 const calls=[];
 const context=createClientContext('https://api.example','https://identity.example','native');
 const call=method=>async(path,options)=>{
  calls.push({method,path,options});return {data,response:{ok:status===200,status}};
 };
 return {ops:platformOfferOperations({...context,api:{GET:call('GET'),POST:call('POST')}}),calls};
}
test('platform offer reads validate scope and exact terms',async()=>{
 const f=fixture(state);
 assert.deepEqual(await f.ops.operatorPlatformOffers(session,10),state);
 assert.deepEqual(await f.ops.storePlatformOffers(session,10),state);
 assert.deepEqual(f.calls.map(c=>c.path),['/operator/stores/{id}/platform-offers','/stores/{id}/platform-offers']);
 for(const change of [{versionId:'invalid'},{spentMinor:101},{discountValue:0},{state:'unknown'},
  {discountType:'percent_bps',discountValue:10001},{endsAt:input.startsAt},{extra:true}]){
  await assert.rejects(fixture({...state,versions:[{...row,...change}]}).ops.storePlatformOffers(session,10),{status:503});
 }
 await assert.rejects(fixture({...state,versions:[row,row]}).ops.storePlatformOffers(session,10),{status:503});
});
test('platform commands preserve request identity and reject invalid inputs',async()=>{
 const f=fixture({versionId:version});
 await f.ops.proposePlatformOffer(session,10,input);
 await f.ops.consentPlatformOffer(session,10,version);
 await f.ops.actPlatformOffer(session,version,{requestId:version,enable:true});
 assert.deepEqual(f.calls.map(c=>c.path),['/operator/stores/{id}/platform-offers',
  '/stores/{id}/platform-offers/{versionId}/consent','/operator/platform-offers/{versionId}/action']);
 assert.deepEqual(f.calls[0].options.body,input);
 assert.deepEqual(f.calls[2].options.body,{requestId:version,enable:true});
 assert.deepEqual(f.calls[0].options.headers,{'X-Session-Token':session.token});
 await assert.rejects(f.ops.proposePlatformOffer(session,10,{...input,discountValue:0}),{status:400});
 await assert.rejects(fixture({versionId:'invalid'}).ops.consentPlatformOffer(session,10,version),{status:503});
 assert.equal(f.calls.length,3);
});
