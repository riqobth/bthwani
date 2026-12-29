import test from 'node:test';
import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
registerHooks({resolve(specifier,context,nextResolve){
 if((specifier.startsWith('./')||specifier.startsWith('../'))&&!/\.(ts|mjs|js)$/.test(specifier))
  return nextResolve(specifier+'.ts',context);
 return nextResolve(specifier,context);
}});
const {orderItemRemovalOperations}=await import('./order-item-removal.ts');

const key='11111111-1111-4111-8111-111111111111';
const proposal={proposalId:key,orderId:7,expectedRevision:'4',itemIds:[2],reason:'غير متوفر',
 state:'pending',resultRevision:null,quote:{currentTotalMinor:100,newTotalMinor:60,subtotalMinor:70,
 discountMinor:10,currency:'SAR',currentWalletMinor:100,newWalletMinor:60,currentCashMinor:0,newCashMinor:0,walletReleaseMinor:40}};
function fixture(data,status=200){
 const calls=[];
 const request=async(...args)=>{calls.push(args);return {data,response:{ok:status===200,status}}};
 return {calls,ops:orderItemRemovalOperations({api:{GET:request,POST:request},writeHeaders:()=>({}),bounded:f=>f(undefined)})};
}
test('reads scoped proposal and permits an absent proposal',async()=>{
 const f=fixture(proposal);
 assert.deepEqual(await f.ops.readOrderItemRemoval({},7),proposal);
 assert.equal(f.calls[0][0],'/orders/{id}/item-removal/proposal');
 assert.equal(await fixture(null).ops.readStoreOrderItemRemoval({},3,7),null);
});
test('checks response scope, state and exact financial amounts',async()=>{
 for(const patch of [{orderId:8},{itemIds:[2,2]},{state:'accepted'},{expectedRevision:'04'},
  {quote:{...proposal.quote,newTotalMinor:61}},{quote:{...proposal.quote,walletReleaseMinor:3}},
  {quote:{...proposal.quote,currency:'sar'}}]){
  await assert.rejects(fixture({...proposal,...patch}).ops.readOrderItemRemoval({},7),{status:503});
 }
 const unpaid={...proposal,quote:{...proposal.quote,walletReleaseMinor:0}};
 assert.deepEqual(await fixture(unpaid).ops.readOrderItemRemoval({},7),unpaid);
});
test('writes check exact commands and consent results',async()=>{
 const input={requestId:key,expectedRevision:'4',itemIds:[2],reason:'غير متوفر'};
 assert.deepEqual(await fixture(proposal).ops.proposeStoreOrderItemRemoval({},3,7,input),proposal);
 await assert.rejects(fixture(proposal).ops.proposeStoreOrderItemRemoval({},3,7,{...input,itemIds:[3,2]}),{status:400});
 const decision={requestId:key,expectedRevision:'4',proposalId:key,accept:true};
 const accepted={...proposal,state:'accepted',resultRevision:'5'};
 assert.deepEqual(await fixture(accepted).ops.decideOrderItemRemoval({},7,decision),accepted);
 await assert.rejects(fixture(proposal).ops.decideOrderItemRemoval({},7,decision),{status:503});
 await assert.rejects(fixture({},409).ops.decideOrderItemRemoval({},7,decision),{status:409});
});
