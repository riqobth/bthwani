const {test}=require('node:test');
const {registerHooks}=require('node:module');
const {pathToFileURL}=require('node:url');
const path=require('node:path');
const equal=(a,b)=>{if(a!==b)throw new Error('Unexpected history validation result')};
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}
 catch(error){
  if(specifier.startsWith('.')&&!path.extname(specifier))return next(specifier+'.ts',context);
  throw error;
 }
}});
const load=()=>import(pathToFileURL(path.resolve(__dirname,'../../../packages/api-client/src/validation/count-approval-history.ts')).href);
const id='10000000-0000-4000-8000-000000000001';
const entry={requestId:id,expectedMovement:'30',physicalQty:3,expectedQty:'5',differenceQty:'-2',
 reason:'فرق العد',approvedBy:'42',unit:'قطعة',lotCount:true,lotId:id,lotCode:'A',recordedAt:'2026-12-22T12:00:00Z'};
const page={storeId:1,itemId:2,stockId:id,entries:[entry],next:null};
test('history validates scope, signed quantities and lot evidence',async()=>{
 const {parseCountApprovalHistory:parse}=await load();
 const reject=(value,before)=>{try{parse(value,1,2,id,before)}catch(e){equal(e.status,503);return}throw new Error('Accepted invalid history')};
 equal(parse(page,1,2,id).entries.length,1);
 for(const change of [{requestId:'bad'},{expectedMovement:'0'},{physicalQty:-1},{expectedQty:'05'},
  {differenceQty:'2'},{reason:' '},{approvedBy:'0'},{unit:''},{unit:'x'.repeat(41)},{lotCount:false},{lotId:null},
  {lotCode:''},{recordedAt:'bad'}])reject({...page,entries:[{...entry,...change}]});
 for(const change of [{storeId:2},{itemId:3},{stockId:'bad'},{next:'30'},{extra:true}])reject({...page,...change});
 let returnCheck=false;
 try{parse({...page,stockId:'bad'},1,2,'bad')}catch(e){equal(e.status,503);returnCheck=true}
 equal(returnCheck,true);
 reject(page,'30');
 reject({...page,entries:[entry,entry]});
 equal(parse({...page,entries:[{...entry,lotCount:false,lotId:null,lotCode:null}]},1,2,id).entries.length,1);
});
test('history cursors descend and bind the next page to the last row',async()=>{
 const {parseCountApprovalHistory:parse}=await load();
 const entries=Array.from({length:20},(_,i)=>({...entry,expectedMovement:String(30-i)}));
 equal(parse({...page,entries,next:'11'},1,2,id,'31').next,'11');
 for(const value of [{...page,entries,next:'12'},{...page,entries:[...entries,entry],next:null},
  {...page,entries:[entry,{...entry,expectedMovement:'31'}]}]){
  try{parse(value,1,2,id)}catch(e){equal(e.status,503);continue}throw new Error('Accepted invalid cursor');
 }
});
