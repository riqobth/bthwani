import assert from 'node:assert/strict';
import {registerHooks} from 'node:module';
import test from 'node:test';
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}catch(error){
  if(specifier.startsWith('.')&&!/\.[a-z]+$/i.test(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const {gtinOperations}=await import('./gtin.ts');
const {sameCatalogOfferIdentity}=await import('./offer-identity.ts');
const identity={productId:3,variantId:4,title:'حليب',label:'عبوة',unit:'قطعة'};
const label={storeId:2,itemId:12,gtin:'04006381333931',identity};
test('reads a Store-bound approved label and rejects invalid identifiers and identities',async()=>{
 let data=label,seen;
 const ops=gtinOperations({api:{GET:async(path,options)=>{seen={path,options};return {response:{ok:true},data}}},
  headers:()=>({}),bounded:run=>run(new AbortController().signal)});
 const session={mode:'browser'};
 assert.deepEqual(await ops.ownerBarcodeLabel(session,2,12),label);
 assert.equal(seen.options.cache,'no-store');
 assert.equal(seen.path,'/stores/{id}/items/{itemId}/barcode-label');
 data={...label,gtin:''};assert.equal((await ops.ownerBarcodeLabel(session,2,12)).gtin,'');
 for(const invalid of [{...label,itemId:13},{...label,storeId:3},{...label,gtin:'04006381333932'},
  {...label,identity:{...identity,variantId:0}},{...label,identity:{...identity,unit:' '}},
  {...label,extra:true}]){
  data=invalid;await assert.rejects(()=>ops.ownerBarcodeLabel(session,2,12));
 }
 assert.equal(sameCatalogOfferIdentity(identity,{...identity}),true);
 for(const changed of [{variantId:5},{productId:5},{title:'جديد'},{label:'خيار'},{unit:'كغ'}])
  assert.equal(sameCatalogOfferIdentity(identity,{...identity,...changed}),false);
});
