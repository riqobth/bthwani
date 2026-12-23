const {test}=require('node:test');
const assert=require('node:assert/strict');
const {registerHooks}=require('node:module');
const {pathToFileURL}=require('node:url');
const path=require('node:path');

// Node resolves the same extensionless TypeScript imports used by the client.
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}
 catch(error){
  if(specifier.startsWith('.')&&!path.extname(specifier))return next(specifier+'.ts',context);
  throw error;
 }
}});
const source=path.resolve(__dirname,'../../../packages/api-client/src/operations/product-categories.ts');
test('category operations reject invalid commands before calling the API',async()=>{
 const {productCategoryOperations}=await import(pathToFileURL(source).href);
 let calls=0;
 const api={POST:async()=>{calls++;return {response:{ok:false,status:503}}}};
 const ops=productCategoryOperations({api,headers:()=>({}),writeHeaders:()=>({}),bounded:fn=>fn(undefined)});
 const fields={nameAr:'حبوب',nameEn:'Grains',aliases:['أرز'],active:true};
 for(const requestId of ['', 'bad','00000000-0000-0000-0000-000000000000']){
  await assert.rejects(ops.createOperatorProductCategory({}, {...fields,requestId}),e=>e.status===400);
 }
 for(const titles of [[],[''],[' x'],Array(101).fill('أرز')]){
  await assert.rejects(ops.suggestStoreProductCategories({},7,titles),e=>e.status===400);
 }
 assert.equal(calls,0);
});
