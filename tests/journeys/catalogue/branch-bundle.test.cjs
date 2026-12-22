const {test}=require('node:test');
const equal=(actual,expected)=>{if(actual!==expected)throw new Error('Unexpected assembly validation result')};
const {registerHooks}=require('node:module');
const {pathToFileURL}=require('node:url');
const path=require('node:path');
const root=path.resolve(__dirname,'../../..');
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}
 catch(error){
  if(specifier.startsWith('.')&&!path.extname(specifier))return next(`${specifier}.ts`,context);
  throw error;
 }
}});
const load=()=>import(pathToFileURL(path.join(root,'packages/api-client/src/operations/inventory.ts')).href);
const id='10000000-0000-4000-8000-000000000001';
const base={requestId:id,recipeId:id,outputItemId:1,bundles:2};
test('assembly commands retain optional location and lot intent',async()=>{
 const {validBundleAssemblyInput:valid}=await load();
 for(const extra of [{},{branchId:id},{outputLotCode:'OUT'},{branchId:id,outputLotCode:'OUT'}])
  equal(valid({...base,...extra}),true);
 for(const extra of [{branchId:null},{branchId:undefined},{branchId:'00000000-0000-0000-0000-000000000000'},
  {branchId:'invalid'},{outputLotCode:''},{outputLotCode:' OUT'},{other:id}])
  equal(valid({...base,...extra}),false);
 for(const bundles of [0,-1,1.5,10001,NaN])equal(valid({...base,bundles,branchId:id}),false);
});
