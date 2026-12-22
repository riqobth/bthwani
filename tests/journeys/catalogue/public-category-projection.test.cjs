const {test}=require('node:test');
const assert=require('node:assert/strict');
const {registerHooks}=require('node:module');
const {pathToFileURL}=require('node:url');
const path=require('node:path');
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}
 catch(error){
  if(specifier.startsWith('.')&&!path.extname(specifier))return next(specifier+'.ts',context);
  throw error;
 }
}});
test('public category metadata is validated before it reaches Customer views',async()=>{
 const {parseOffer}=await import(pathToFileURL(path.resolve(__dirname,'../../../packages/api-client/src/validation/catalog.ts')).href);
 const offer={id:1,storeId:2,title:'حليب',unit:'قطعة',priceMinor:100,currency:'YER',stockQty:3};
 const category={id:4,nameAr:'ألبان',nameEn:'Dairy',aliases:['حليب']};
 assert.deepEqual(parseOffer({...offer,category}),{...offer,category});
 assert.deepEqual(parseOffer(offer),offer);
 const boundary={...category,nameAr:'أ'.repeat(120),nameEn:'',aliases:['abc','x'.repeat(80),...Array(6).fill('حليب')]};
 assert.deepEqual(parseOffer({...offer,category:boundary}).category,boundary);
 assert.equal(parseOffer({...offer,category:{...category,nameEn:'x'.repeat(120)}}).category.nameEn.length,120);
 for(const invalid of [null,{...category,id:0},{...category,aliases:['a']},{...category,extra:true}]){
  assert.throws(()=>parseOffer({...offer,category:invalid}),error=>error.status===503);
 }
 for(const invalid of [
  {...category,aliases:Array(9).fill('حليب')},
  {...category,aliases:['x'.repeat(81)]},
  {...category,aliases:{length:0}},
  {...category,nameEn:' '},
  {...category,nameAr:''},
  {...category,nameAr:'أ'.repeat(121)},
  {...category,nameEn:'x'.repeat(121)},
 ]){
  assert.throws(()=>parseOffer({...offer,category:invalid}),error=>error.status===503);
 }
});
