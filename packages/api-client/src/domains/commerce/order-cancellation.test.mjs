import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,nextResolve){
 if((specifier.startsWith('./')||specifier.startsWith('../'))&&!/\.(ts|mjs|js)$/.test(specifier))
  return nextResolve(`${specifier}.ts`,context);
 return nextResolve(specifier,context);
}});
const {orderCancellationOperations}=await import('./order-cancellation.ts');
const choices={customerPending:true,customerAccepted:false,customerReady:false,merchantRejectPending:true};
const input={requestId:'00000000-0000-4000-8000-000000000001',expectedVersion:3,...choices};
const policy={...choices,version:7,publishedAt:'2026-12-29T00:00:00Z'};
const preview={orderId:4,revision:'2',policyVersion:7,allowed:true,reason:'allowed',effect:'release_hold'};
function fixture(data,status=200){
 const calls=[];
 const request=async(path,options)=>{calls.push({path,options});return {data,response:{ok:status===200,status}}};
 return {calls,ops:orderCancellationOperations({api:{GET:request,POST:request},headers:()=>({}),writeHeaders:()=>({}),
  bounded:run=>run(new AbortController().signal)})};
}
test('publication checks identity, explicit choices and exact receipt',async()=>{
 const f=fixture(policy);
 assert.deepEqual(await f.ops.publishOperatorCancellationPolicy({},input),policy);
 assert.equal(f.calls[0].path,'/operator/commerce/cancellation-policy');
 assert.equal(await fixture(null).ops.operatorCancellationPolicy({}),null);
 for(const patch of [{requestId:'bad'},{expectedVersion:-1},{customerReady:null}])
  await assert.rejects(f.ops.publishOperatorCancellationPolicy({},{...input,...patch}),{status:400});
 await assert.rejects(fixture({...policy,customerReady:true}).ops.publishOperatorCancellationPolicy({},input),{status:503});
 await assert.rejects(fixture({...policy,version:3}).ops.publishOperatorCancellationPolicy({},input),{status:503});
});
test('previews require matching scope and consistent effect and reason',async()=>{
 const f=fixture(preview);
 assert.deepEqual(await f.ops.customerOrderCancellationPreview({},4),preview);
 assert.deepEqual(await f.ops.merchantOrderCancellationPreview({},2,4),preview);
 assert.equal(f.calls[1].path,'/stores/{id}/orders/{orderId}/cancellation/preview');
 for(const patch of [{orderId:5},{revision:'0'},{policyVersion:null},{effect:'review'},{reason:'policy'}])
  await assert.rejects(fixture({...preview,...patch}).ops.customerOrderCancellationPreview({},4),{status:503});
 const review={...preview,allowed:false,reason:'financial_review',effect:'review'};
 assert.deepEqual(await fixture(review).ops.customerOrderCancellationPreview({},4),review);
 const denied={...preview,allowed:false,reason:'unconfigured',policyVersion:null,effect:null};
 assert.deepEqual(await fixture(denied).ops.customerOrderCancellationPreview({},4),denied);
 await assert.rejects(f.ops.merchantOrderCancellationPreview({},0,4),{status:400});
 await assert.rejects(fixture({},403).ops.customerOrderCancellationPreview({},4),{status:403});
});
