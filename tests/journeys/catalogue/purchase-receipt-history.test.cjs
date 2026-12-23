const {test}=require('node:test');
const {registerHooks}=require('node:module');
const {pathToFileURL}=require('node:url');
const path=require('node:path');
const equal=(a,b)=>{if(a!==b)throw new Error('Unexpected purchase history result')};
registerHooks({resolve(specifier,context,next){
 try{return next(specifier,context)}
 catch(error){
  if(specifier.startsWith('.')&&!path.extname(specifier))return next(specifier+'.ts',context);
  throw error;
 }
}});
const load=()=>import(pathToFileURL(path.resolve(__dirname,'../../../packages/api-client/src/validation/purchase-receipt-history.ts')).href);
const id='10000000-0000-4000-8000-000000000001';
const other='10000000-0000-4000-8000-000000000002';
const row={orderId:id,requestId:other,storeId:1,itemId:2,stockId:id,quantity:3,reference:'delivery',
 unit:'قطعة',branchId:id,branchName:'فرع',lotCode:'A',expiresOn:'2090-12-31',recordedAt:'2026-12-22T12:00:00Z'};
test('receipt history binds order, scope, location and lot evidence',async()=>{
 const {parsePurchaseReceiptHistory:parse}=await load();
 const reject=(value,before)=>{try{parse(value,1,2,id,before)}catch(e){equal(e.status,503);return}throw new Error('Accepted invalid history')};
 equal(parse([row],1,2,id).length,1);
 equal(parse([{...row,branchId:null,branchName:null,lotCode:null,expiresOn:null}],1,2,id).length,1);
 for(const change of [{orderId:other},{storeId:2},{itemId:3},{requestId:'bad'},{stockId:'bad'},
  {quantity:0},{quantity:1.5},{branchId:'bad'},{reference:' '},{unit:'x'.repeat(41)},{branchId:null},{branchName:''},
  {lotCode:null},{expiresOn:'2026-02-30'},{recordedAt:'bad'}])reject([{...row,...change}]);
 reject([row],other);reject([row,row]);reject([{...row,extra:true}]);
});
test('receipt history bounds pages and orders timestamps',async()=>{
 const {parsePurchaseReceiptHistory:parse}=await load();
 const older={...row,requestId:id,recordedAt:'2026-12-21T12:00:00Z'};
 equal(parse([row,older],1,2,id).length,2);
 equal(parse([{...row,quantity:1},{...row,requestId:id}],1,2,id).length,2);
 for(const rows of [[older,row],Array(101).fill(row)]){
  try{parse(rows,1,2,id)}catch(e){equal(e.status,503);continue}throw new Error('Accepted invalid page');
 }
});
