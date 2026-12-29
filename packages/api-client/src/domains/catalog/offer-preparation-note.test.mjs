import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const {offerPreparationNoteOperations,validPreparationNoteText,validSaveOfferPreparationNoteInput}=await import('./offer-preparation-note.ts');
const {parseOffer}=await import('./catalog-validation.ts');
const {parseVariableOffer}=await import('./measured-quantity.ts');
const {parseReviewedCheckout,parseOrderLineItem}=await import('../commerce/commerce-validation.ts');
const version='a'.repeat(64),key='11111111-1111-4111-8111-111111111111';
const input={requestId:key,expectedRevision:0,identityVersion:version,enabled:true};
const receipt={storeId:2,itemId:12,identityVersion:version,revision:1,enabled:true,stale:false};
const identity={productId:3,variantId:4,title:'خبز',label:'عادي',unit:'عبوة'};
test('validates preparation text and fenced permission commands',()=>{
 assert.equal(validPreparationNoteText('🍞'.repeat(300)),true);
 for(const text of ['', ' بدون ملح','بدون\nملح','🍞'.repeat(301),null])assert.equal(validPreparationNoteText(text),false);
 assert.equal(validSaveOfferPreparationNoteInput(input),true);
 assert.equal(validSaveOfferPreparationNoteInput({...input,expectedRevision:null}),false);
 assert.equal(validSaveOfferPreparationNoteInput({...input,identityVersion:''}),false);
});
test('checks scoped receipts and rejects altered saves',async()=>{
 const session={};let data={...receipt,identity};
 const call=async()=>({response:{ok:true},data});
 const ops=offerPreparationNoteOperations({api:{GET:call,PUT:call},contexts:new WeakMap([[session,'scope']]),
  headers:()=>({}),bounded:run=>run(new AbortController().signal)});
 assert.deepEqual(await ops.ownerOfferPreparationNote(session,2,12),data);
 await assert.rejects(()=>ops.ownerOfferPreparationNote({},2,12));
 data=receipt;
 assert.deepEqual(await ops.saveOfferPreparationNote(session,2,12,input),receipt);
 data={...receipt,enabled:false};
 await assert.rejects(()=>ops.saveOfferPreparationNote(session,2,12,input));
});
test('keeps the identity fence on offers and reviewed notes, and text on order lines',()=>{
 const offer={id:12,storeId:2,title:'خبز',unit:'عبوة',priceMinor:100,currency:'YER',centralPickup:true,pickupBranchIds:[]};
 const permission={preparationNoteAllowed:true,preparationNoteIdentityVersion:version};
 assert.equal(parseOffer({...offer,...permission}).preparationNoteIdentityVersion,version);
 assert.throws(()=>parseOffer({...offer,preparationNoteAllowed:true}));
 const measured={itemId:12,storeId:2,title:'تمر',kind:'mass',baseUnit:'غ',basisBase:1000,rateMinor:100,
  currency:'YER',revision:'1',centralPickup:true,pickupBranchIds:[]};
 assert.equal(parseVariableOffer({...measured,...permission},2).preparationNoteIdentityVersion,version);
 const expected={title:'خبز',unit:'عبوة',priceMinor:100,currency:'YER'};
 const review={requestId:key,storeId:2,items:[{itemId:12,quantity:1,expected,preparationNote:{text:'بدون ملح',identityVersion:version}}],expectedTotalMinor:100};
 assert.deepEqual(parseReviewedCheckout(review,400).items[0].preparationNote,review.items[0].preparationNote);
 assert.throws(()=>parseReviewedCheckout({...review,items:[{...review.items[0],preparationNote:{text:'بدون ملح'}}]},400));
 const line={itemId:12,title:'خبز',unit:'عبوة',unitPriceMinor:100,quantity:1,lineTotalMinor:100,preparationNote:'بدون ملح'};
 assert.equal(parseOrderLineItem(line).preparationNote,'بدون ملح');
});
