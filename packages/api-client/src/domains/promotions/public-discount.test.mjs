import test from 'node:test';
import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
registerHooks({resolve(specifier,context,next){
 if(specifier.startsWith('.')&&!/\.(ts|mjs|js)$/.test(specifier))return next(`${specifier}.ts`,context);
 return next(specifier,context);
}});
const {parsePublicDiscountQuote}=await import('./public-discount.ts');
test('public discount quotes require exact merchant-funded arithmetic',()=>{
 const discount={campaignId:1,code:'SAVE60',title:'Offer',fundingSource:'merchant',discountMinor:60,finalSubtotalMinor:140};
 assert.deepEqual(parsePublicDiscountQuote({discount,finalSubtotalMinor:140},200),{discount,finalSubtotalMinor:140});
 assert.equal(parsePublicDiscountQuote({discount:{...discount,fundingSource:'platform'},finalSubtotalMinor:140},200).discount.fundingSource,'platform');
 assert.deepEqual(parsePublicDiscountQuote({discount:null,finalSubtotalMinor:200},200),{discount:null,finalSubtotalMinor:200});
 for(const value of [{discount:null,finalSubtotalMinor:140},{discount:{...discount,fundingSource:'unknown'},finalSubtotalMinor:140},
  {discount:{...discount,discountMinor:59},finalSubtotalMinor:140},{discount:{...discount,campaignId:0},finalSubtotalMinor:140}]){
  assert.throws(()=>parsePublicDiscountQuote(value,200));
 }
});
const {parseReviewedCheckout}=await import('../commerce/commerce-validation.ts');
test('automatic measured review survives serialization and rejects changed totals',()=>{
 const body={requestId:'00000000-0000-4000-8000-000000000001',storeId:1,handoverMethod:'pickup',
  centralPickup:{name:'Store',city:'City',address:'Address'},expectedTotalMinor:900,
  automaticDiscountReview:{campaignId:7,code:'SAVE10',discountMinor:100},
  items:[{itemId:2,quantity:1,expected:{title:'Item',unit:'1000 غ',currency:'USD',priceMinor:1000},
   measuredQuantity:{kind:'mass',baseUnit:'غ',requestedBase:1000,basisBase:1000,rateMinor:1000,currency:'USD',offerRevision:'1',amountMinor:1000}}]};
 assert.deepEqual(parseReviewedCheckout(JSON.parse(JSON.stringify(body)),400).automaticDiscountReview,body.automaticDiscountReview);
 assert.equal(parseReviewedCheckout(body,400).expectedTotalMinor,900);
 assert.throws(()=>parseReviewedCheckout({...body,expectedTotalMinor:1},400));
 assert.throws(()=>parseReviewedCheckout({...body,couponCode:'PRIVATE'},400));
});
