import test from 'node:test';
import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
registerHooks({resolve(s,c,next){return next((s.startsWith('./')||s.startsWith('../'))&&!/\.(ts|mjs|js)$/.test(s)?`${s}.ts`:s,c)}});
const {loyaltyReviewOperations}=await import('./loyalty-reviews.ts');
const row={orderId:9,storeId:3,currency:'YER',goodsSubtotalMinor:1600,discountMinor:0,
 candidateRevisionIds:[2],reasons:['shortfall_review'],shortfallPoints:2,reviewCount:1};
function fixture(data,status=200){
 const calls=[];
 const GET=async(...args)=>{calls.push(args);return {data,response:{ok:status===200,status}}};
 return {calls,ops:loyaltyReviewOperations({api:{GET},writeHeaders:()=>({}),bounded:f=>f(undefined)})};
}
test('reviews validate scope, cursors and server data',async()=>{
 const page={items:[row],nextBeforeOrderId:null};
 const f=fixture(page);assert.deepEqual(await f.ops.readLoyaltyReviewPage({},10),page);
 assert.equal(f.calls[0][1].params.query.beforeOrderId,10);
 await assert.rejects(f.ops.readLoyaltyReviewPage({},0),{status:400});
 for(const bad of [{...row,orderId:10},{...row,discountMinor:1601},{...row,reasons:['invented']},
  {...row,candidateRevisionIds:[2,2]},{...row,shortfallPoints:-1},{...row,extra:true}]){
  await assert.rejects(fixture({...page,items:[bad]}).ops.readLoyaltyReviewPage({},10),{status:503});
 }
 await assert.rejects(fixture({...page,items:[row,row]}).ops.readLoyaltyReviewPage({}),{status:503});
 await assert.rejects(fixture({...page,nextBeforeOrderId:9}).ops.readLoyaltyReviewPage({}),{status:503});
 await assert.rejects(fixture(null,403).ops.readLoyaltyReviewPage({}),{status:403});
});

test('cursor follows the last row of a full descending page',async()=>{
 const items=Array.from({length:100},(_,i)=>({...row,orderId:200-i}));
 const page={items,nextBeforeOrderId:101};
 assert.deepEqual(await fixture(page).ops.readLoyaltyReviewPage({},201),page);
 await assert.rejects(fixture({...page,nextBeforeOrderId:102}).ops.readLoyaltyReviewPage({},201),{status:503});
 await assert.rejects(fixture({...page,items:[...items].reverse()}).ops.readLoyaltyReviewPage({},201),{status:503});
});
