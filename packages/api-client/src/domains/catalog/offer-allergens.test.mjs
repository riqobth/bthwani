import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const {offerAllergenOperations,validAllergenDeclaration,validSaveOfferAllergensInput}=await import('./offer-allergens.ts');
const version='a'.repeat(64),key='11111111-1111-4111-8111-111111111111';
const declaration={contains:['حليب'],mayContain:['لوز']};
const input={requestId:key,expectedRevision:0,identityVersion:version,declaration};
const receipt={storeId:2,itemId:12,identityVersion:version,revision:1,declaration};
const fixed={id:12,storeId:2,title:'منتج',unit:'عبوة',priceMinor:100,currency:'USD',centralPickup:true,pickupBranchIds:[]};
const measured={itemId:12,storeId:2,title:'منتج',kind:'mass',baseUnit:'غ',basisBase:1000,rateMinor:100,
 currency:'USD',revision:'1',centralPickup:true,pickupBranchIds:[]};
test('validates bounded, explicit declarations and command identity',()=>{
 assert.equal(validAllergenDeclaration(null),true);
 assert.equal(validAllergenDeclaration(declaration),true);
 for(const invalid of [{contains:[],mayContain:[]},{contains:['Milk'],mayContain:['milk']},
  {contains:[' milk'],mayContain:[]},{contains:['x'.repeat(81)],mayContain:[]},
  {contains:[null],mayContain:[]},{contains:['milk'],mayContain:[],extra:1},undefined])
  assert.equal(validAllergenDeclaration(invalid),false);
 assert.equal(validSaveOfferAllergensInput(input),true);
 assert.equal(validSaveOfferAllergensInput({...input,expectedRevision:null}),false);
 assert.equal(validSaveOfferAllergensInput({...input,requestId:key.toUpperCase().replace('1111','AAAA')}),false);
});
test('binds reads and writes to the same offer and rejects mixed or changed receipts',async()=>{
 const session={mode:'browser'};
 let data={...receipt,identity:{productId:3,variantId:4,title:'منتج',label:'خيار',unit:'عبوة'},stale:false},seen;
 const call=async(path,options)=>{seen={path,options};return {response:{ok:true},data}};
 const ops=offerAllergenOperations({api:{GET:call,PUT:call},contexts:new WeakMap([[session,'scope']]),
  headers:()=>({}),bounded:run=>run(new AbortController().signal)});
 assert.deepEqual(await ops.ownerOfferAllergens(session,2,12),data);
 assert.equal(seen.options.cache,'no-store');
 await assert.rejects(()=>ops.ownerOfferAllergens({},2,12));
 data=receipt;
 assert.deepEqual(await ops.saveOfferAllergens(session,2,12,input),receipt);
 assert.deepEqual(seen.options.body,input);
 data={...receipt,declaration:{contains:['سمسم'],mayContain:[]}};
 await assert.rejects(()=>ops.saveOfferAllergens(session,2,12,input));
 data={kind:'fixed',offer:fixed,declaration};
 assert.deepEqual(await ops.publicOfferAllergens(2,12),data);
 data={kind:'measured',offer:measured,declaration:null};
 assert.deepEqual(await ops.publicOfferAllergens(2,12),data);
 data={kind:'measured',offer:{...measured,itemId:13},declaration};
 await assert.rejects(()=>ops.publicOfferAllergens(2,12));
 data={kind:'fixed',offer:{...fixed,stockQty:4},declaration};
 await assert.rejects(()=>ops.publicOfferAllergens(2,12));
 data={kind:'fixed',offer:{...fixed,storeId:3},declaration};
 await assert.rejects(()=>ops.publicOfferAllergens(2,12));
});
