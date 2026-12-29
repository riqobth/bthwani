import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(specifier+'.ts',context);
  throw error;
 }
}});
const {codReferralOperations,parseCodDiscrepancies}=await import('./cod-discrepancies.ts');
const requestId='00000000-0000-4000-8000-000000000001';
const review={orderId:4,revision:1,actorId:9,requestId,action:'refer_to_finance',reason:'مراجعة الفرق',createdAt:'2026-01-01T00:00:00Z'};
test('referral read and write bind the original request and ordered history',async()=>{
 let data=[review];
 const api={
  GET:async()=>({response:{ok:true},data}),
  POST:async(_path,options)=>{assert.equal(options.body.requestId,requestId);return {response:{ok:true},data:review}},
 };
 const ops=codReferralOperations({api,headers:()=>({}),writeHeaders:()=>({}),bounded:fn=>fn(undefined)});
 assert.deepEqual(await ops.operatorCodDiscrepancyReviews({},4),[review]);
 assert.deepEqual(await ops.reviewCodDiscrepancy({},4,{requestId,expectedRevision:0,action:'refer_to_finance',reason:review.reason}),review);
 data=[{...review,revision:2,action:'finance_acknowledge'}];
 await assert.rejects(()=>ops.operatorCodDiscrepancyReviews({},4));
 data=[{...review,orderId:5}];
 await assert.rejects(()=>ops.operatorCodDiscrepancyReviews({},4));
 await assert.rejects(()=>ops.reviewCodDiscrepancy({},4,{requestId,expectedRevision:0,action:'refer_to_finance',reason:'Changed'}));
});
test('discrepancy rejects inconsistent differences and duplicates',()=>{
 const row={orderId:4,captainPersonId:8,storeId:2,currency:'YER',expectedMinor:100,netCashMinor:80,differenceMinor:-20,requestId,createdAt:review.createdAt,status:'under_review'};
 assert.equal(parseCodDiscrepancies([row]).length,1);
 assert.throws(()=>parseCodDiscrepancies([{...row,differenceMinor:20}]));
 assert.throws(()=>parseCodDiscrepancies([row,row]));
});
