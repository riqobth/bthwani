import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';

registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context);}
 catch(error){if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);throw error;}
}});
const {deliveryStudyOperations}=await import('./synthetic-delivery.ts');
const {ServiceError}=await import('../../service-error.ts');
const offer={id:'basic',name:'Basic',currency:'YER',price:1200,deliveries:4,days:30,minimum:0,
 storeIds:['123'],published:true,revision:1};
const plan={...offer,fee:400,cost:250};
const estimate={covered:3,savings:0,margin:450,maximumCost:1000,breakEven:3,savingsAtZero:-1200,savingsAtCapacity:400};
const session={mode:'browser'};
function client(data,status=200){
 const response={ok:status>=200&&status<300,status};
 const api={GET:async()=>({data,response}),POST:async()=>({data,response}),PUT:async()=>({data,response})};
 return deliveryStudyOperations({api,headers:()=>({}),writeHeaders:()=>({}),bounded:fn=>fn(new AbortController().signal)});
}
test('public plans reject internal costs and invalid store identities',async()=>{
 assert.deepEqual(await client([offer]).deliveryStudyPlans(session),[offer]);
 for(const row of [plan,{...offer,storeIds:['123','123']},{...offer,revision:0}]){
  await assert.rejects(client([row]).deliveryStudyPlans(session),e=>e instanceof ServiceError&&e.status===503);
 }
 assert.deepEqual(await client([plan]).operatorDeliveryStudyPlans(session),[plan]);
});
test('subscription absence and snapshot are read through the same contract',async()=>{
 assert.equal(await client(undefined,404).deliveryStudySubscription(session),null);
 const sub={id:'00000000-0000-4000-8000-000000000001',plan:offer,started:'2026-01-01T00:00:00Z',ends:'2026-01-31T00:00:00Z',cancelled:false};
 assert.deepEqual(await client(sub).startDeliveryStudy(session,offer,sub.id),sub);
 await assert.rejects(client({...sub,plan}).deliveryStudySubscription(session),e=>e.status===503);
});
test('scenario responses reject inconsistent lifecycle data and preserve conflict statuses',async()=>{
 const input={planId:'basic',revision:1,used:3,actions:[]};
 assert.deepEqual(await client({estimate}).evaluateDeliveryStudy(session,input),{estimate});
 await assert.rejects(client({estimate,subscription:{startsDay:4,endsDay:3,cancelled:false,renewalConsent:true,orders:[]}})
  .evaluateDeliveryStudy(session,input),e=>e.status===503);
 await assert.rejects(client(undefined,409).evaluateDeliveryStudy(session,input),e=>e.status===409);
});
